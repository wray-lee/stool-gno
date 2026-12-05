// Package stool is a reservation board with a no-show deposit.
//
// A host opens a table: seats, a deposit in ugnot, and a round length in
// blocks. A guest books a seat and pays the deposit. The guest checks in
// before the round ends and gets the deposit back. A guest who does not check
// in forfeits it, and the forfeited deposits are split among the guests of the
// same round who did check in. The host takes the pot only if nobody checked
// in. A guest can book one seat per round.
//
// Every (table, round) keeps its coins at its own sub-realm address:
//
//	chain.DerivePkgSubAddr(pkgPath, "round/<table>/<round>")
//
// The address depends only on the table id and the round, so anyone can
// compute it off-chain, read its balance with a plain bank query, and check
// that it covers the deposits booked for that round. Realm state stores no
// balances.
package stool

import (
	"chain"
	"chain/banker"
	"chain/runtime"
	"chain/runtime/unsafe"
	"strconv"

	"gno.land/p/nt/avl/v0"
)

const (
	// pkgPath is the deployed path: the owner's own address namespace on
	// onyx-1, which needs no registration. CLI, docs and demo use this path.
	pkgPath = "gno.land/r/g15f7sdzduxh5umchk433z275xz8gnw8lqmsa4te/stool"

	maxSeats   = 50
	maxWindow  = 1000000           // blocks; about 38 days at one block per 3.3s
	maxDeposit = int64(1000000000) // 1000 GNOT per seat
)

// Table is a recurring reservation offer from one host.
type Table struct {
	Host    address
	Name    string
	Seats   int
	Deposit int64 // ugnot per seat
	Window  int64 // blocks per round
	Open    bool
}

// Booking is one reserved seat.
type Booking struct {
	Table   int
	Guest   address
	Deposit int64
	Round   int64
	Checked bool
	Settled bool
}

var (
	tables    avl.Tree // pad(tableID) -> *Table
	books     avl.Tree // pad(bookingID) -> *Booking
	roundIdx  avl.Tree // pad(tableID)/pad(round)/pad(bookingID) -> bookingID
	occupancy avl.Tree // pad(tableID)/pad(round) -> int
	closed    avl.Tree // pad(tableID)/pad(round) -> bool
	bookedBy  avl.Tree // pad(tableID)/pad(round)/address -> bookingID

	nextTable int
	nextBook  int
)

// ---------------------------------------------------------------------------
// keys and addresses

func pad(n int) string {
	s := strconv.Itoa(n)
	for len(s) < 10 {
		s = "0" + s
	}
	return s
}

func roundKey(tableID int, round int64) string {
	return pad(tableID) + "/" + pad(int(round))
}

func roundPrefix(tableID int, round int64) string {
	return roundKey(tableID, round) + "/"
}

// RoundAddress returns the escrow address of one table round. It equals
// chain.DerivePkgSubAddr(pkgPath, "round/<tableID>/<round>").
func RoundAddress(tableID int, round int64) address {
	return chain.DerivePkgSubAddr(pkgPath, "round/"+strconv.Itoa(tableID)+"/"+strconv.FormatInt(round, 10))
}

// CurrentRound is the round a booking made at the current height belongs to:
// the round that is running now.
func CurrentRound(window int64) int64 {
	return runtime.ChainHeight()/window + 1
}

// RoundDeadline is the first height after the check-in window of a round.
// A booking made anywhere in round r has at least one full window to check in:
// round r is booked during [r*w, (r+1)*w) and closes at (r+1)*w.
func RoundDeadline(round int64, window int64) int64 {
	return (round + 1) * window
}

// ---------------------------------------------------------------------------
// writes

// OpenTable offers seats. The caller becomes the host.
//
// deposit is the ugnot a guest pays per seat and gets back on check-in;
// window is the length of a round in blocks. deposit may be 0 (a free table
// still tracks no-shows, it just has nothing to forfeit).
func OpenTable(cur realm, name string, seats int, deposit int64, window int64) int {
	if !cur.Previous().IsUserCall() {
		panic("only an EOA can open a table")
	}
	if name == "" {
		panic("name is required")
	}
	if len(name) > 64 {
		panic("name is too long")
	}
	if seats < 1 || seats > maxSeats {
		panic("seats must be between 1 and 50")
	}
	if deposit < 0 || deposit > maxDeposit {
		panic("deposit must be between 0 and 1000 GNOT")
	}
	if window < 1 || window > maxWindow {
		panic("window must be between 1 and 1000000 blocks")
	}
	nextTable++
	tables.Set(pad(nextTable), &Table{
		Host:    cur.Previous().Address(),
		Name:    name,
		Seats:   seats,
		Deposit: deposit,
		Window:  window,
		Open:    true,
	})
	chain.Emit("TableOpened",
		"id", strconv.Itoa(nextTable),
		"host", cur.Previous().Address().String(),
		"seats", strconv.Itoa(seats),
		"deposit", strconv.FormatInt(deposit, 10),
		"window", strconv.FormatInt(window, 10))
	return nextTable
}

// CloseTable stops new bookings. Bookings already made still settle.
func CloseTable(cur realm, tableID int) {
	t := mustTable(tableID)
	if cur.Previous().Address() != t.Host {
		panic("only the host can close the table")
	}
	if !t.Open {
		panic("table is already closed")
	}
	t.Open = false
	chain.Emit("TableClosed", "id", strconv.Itoa(tableID))
}

// Book reserves one seat in the next round and takes the deposit.
//
// The call must carry exactly the table's deposit, in ugnot.
func Book(cur realm, tableID int) int {
	if !cur.Previous().IsUserCall() {
		panic("only an EOA can book")
	}
	t := mustTable(tableID)
	if !t.Open {
		panic("table is closed")
	}
	if unsafe.OriginSend().AmountOf("ugnot") != t.Deposit {
		panic("send exactly " + strconv.FormatInt(t.Deposit, 10) + "ugnot")
	}
	// Book the next round. RoundDeadline gives every booking a full window.
	round := CurrentRound(t.Window) + 1
	guest := cur.Previous().Address()
	guestKey := roundPrefix(tableID, round) + guest.String()
	if bookedBy.Get(guestKey) != nil {
		panic("already booked this round")
	}
	key := roundKey(tableID, round)
	seat, _ := occupancy.Get(key).(int)
	if seat >= t.Seats {
		panic("no seats left in this round")
	}
	occupancy.Set(key, seat+1)

	nextBook++
	books.Set(pad(nextBook), &Booking{
		Table:   tableID,
		Guest:   guest,
		Deposit: t.Deposit,
		Round:   round,
	})
	roundIdx.Set(roundPrefix(tableID, round)+pad(nextBook), nextBook)
	bookedBy.Set(guestKey, nextBook)

	if t.Deposit > 0 {
		// Park the deposit at the round's own address so the round's
		// balance can be audited without trusting realm state.
		sub := cur.Sub("round/" + strconv.Itoa(tableID) + "/" + strconv.FormatInt(round, 10))
		b := banker.NewBanker(banker.BankerTypeRealmSend, cur)
		b.SendCoins(cur.Address(), sub.Address(), chain.NewCoins(chain.NewCoin("ugnot", t.Deposit)))
	}
	chain.Emit("Booked",
		"id", strconv.Itoa(nextBook),
		"table", strconv.Itoa(tableID),
		"round", strconv.FormatInt(round, 10),
		"guest", cur.Previous().Address().String(),
		"deposit", strconv.FormatInt(t.Deposit, 10))
	return nextBook
}

// CheckIn marks the caller's booking as attending, before the round ends.
func CheckIn(cur realm, bookingID int) {
	b := mustBooking(bookingID)
	if b.Settled {
		panic("booking already settled")
	}
	if cur.Previous().Address() != b.Guest {
		panic("only the guest can check in")
	}
	if b.Checked {
		panic("already checked in")
	}
	t := mustTable(b.Table)
	if runtime.ChainHeight() >= RoundDeadline(b.Round, t.Window) {
		panic("check-in window is closed")
	}
	b.Checked = true
	chain.Emit("CheckedIn", "id", strconv.Itoa(bookingID), "table", strconv.Itoa(b.Table), "round", strconv.FormatInt(b.Round, 10))
}

// CloseRound settles one table round. Anyone may call it once the round has
// ended. Each checked-in guest gets the deposit back plus an equal share of the
// forfeited deposits; the host gets the pot when nobody checked in.
func CloseRound(cur realm, tableID int, round int64) {
	t := mustTable(tableID)
	if round < 1 {
		panic("invalid round")
	}
	if runtime.ChainHeight() < RoundDeadline(round, t.Window) {
		panic("round is still open")
	}
	ck := roundKey(tableID, round)
	if _, done := closed.Get(ck).(bool); done {
		panic("round already closed")
	}
	closed.Set(ck, true)

	addr := RoundAddress(tableID, round)
	prefix := roundPrefix(tableID, round)
	var winners []*Booking
	pot := int64(0)
	roundIdx.Iterate(prefix, prefix+"~", func(_ string, value any) bool {
		b := mustBooking(value.(int))
		if b.Settled {
			return false
		}
		if b.Checked {
			winners = append(winners, b)
		} else {
			pot += b.Deposit
		}
		return false
	})

	if len(winners) == 0 {
		if pot > 0 {
			sendFromRound(cur, tableID, round, t.Host, pot)
		}
	} else {
		share := pot / int64(len(winners))
		rem := pot % int64(len(winners))
		for i, b := range winners {
			amt := b.Deposit + share
			if i == 0 {
				amt += rem
			}
			if amt > 0 {
				sendFromRound(cur, tableID, round, b.Guest, amt)
			}
		}
	}
	roundIdx.Iterate(prefix, prefix+"~", func(_ string, value any) bool {
		b := mustBooking(value.(int))
		b.Settled = true
		bookedBy.Remove(roundPrefix(tableID, round) + b.Guest.String())
		return false
	})
	occupancy.Remove(ck)
	chain.Emit("RoundClosed",
		"table", strconv.Itoa(tableID),
		"round", strconv.FormatInt(round, 10),
		"pot", strconv.FormatInt(pot, 10),
		"winners", strconv.Itoa(len(winners)),
		"escrow", addr.String())
}

func sendFromRound(cur realm, tableID int, round int64, to address, amount int64) {
	sub := cur.Sub("round/" + strconv.Itoa(tableID) + "/" + strconv.FormatInt(round, 10))
	b := banker.NewBanker(banker.BankerTypeRealmSend, sub)
	b.SendCoins(sub.Address(), to, chain.NewCoins(chain.NewCoin("ugnot", amount)))
}

// ---------------------------------------------------------------------------
// reads

func mustTable(id int) *Table {
	v := tables.Get(pad(id))
	if v == nil {
		panic("no such table")
	}
	return v.(*Table)
}

func mustBooking(id int) *Booking {
	v := books.Get(pad(id))
	if v == nil {
		panic("no such booking")
	}
	return v.(*Booking)
}

// TableCount is the number of tables ever opened.
func TableCount() int { return tables.Size() }

// BookingCount is the number of bookings ever made.
func BookingCount() int { return books.Size() }

// GetTable returns one table. The bool is false for an unknown id.
func GetTable(id int) (Table, bool) {
	v := tables.Get(pad(id))
	if v == nil {
		return Table{}, false
	}
	return *v.(*Table), true
}

// BookingRound is the round a booking belongs to, for clients and demos.
func BookingRound(id int) int64 { return mustBooking(id).Round }

// TableDeposit is the exact ugnot a Book call must send for this table.
func TableDeposit(id int) int64 { return mustTable(id).Deposit }

// GetBooking returns one booking. The bool is false for an unknown id.
func GetBooking(id int) (Booking, bool) {
	v := books.Get(pad(id))
	if v == nil {
		return Booking{}, false
	}
	return *v.(*Booking), true
}

// EscrowBalance reads a round's escrow address with a plain bank read. It is
// the audit: the address is derived, so the balance is public chain state and
// not a number this realm reports about itself.
func EscrowBalance(tableID int, round int64) int64 {
	return banker.NewReadonlyBanker().GetCoin(RoundAddress(tableID, round), "ugnot")
}

// RoundBookings lists the booking ids of one table round.
func RoundBookings(tableID int, round int64) []int {
	prefix := roundPrefix(tableID, round)
	out := []int{}
	roundIdx.Iterate(prefix, prefix+"~", func(_ string, value any) bool {
		out = append(out, value.(int))
		return false
	})
	return out
}
