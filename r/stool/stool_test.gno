package stool

import (
	"chain"
	"chain/banker"
	"chain/runtime"
	"strconv"
	"testing"

	"gno.land/p/nt/avl/v0"
	"gno.land/p/nt/uassert/v0"
)

var (
	alice = address("g1jg8mtutu9khhfwc4nxmuhcpftf0pajdhfvsqf5")
	bob   = address("g1us8428u2a5satrlxzagqqa5m6vmuze025anjlj")
	carol = address("g1w4ek2u33ta047h6lta047h6lta047h6ldvdwpn")
)

func reset() {
	tables = avl.Tree{}
	books = avl.Tree{}
	roundIdx = avl.Tree{}
	occupancy = avl.Tree{}
	closed = avl.Tree{}
	bookedBy = avl.Tree{}
	nextTable = 0
	nextBook = 0
}

// fundRealm puts coins at the realm address, as a previous booking would have.
func fundRealm(amount int64) {
	testing.IssueCoins(chain.PackageAddress(pkgPath), chain.Coins{chain.NewCoin("ugnot", amount)})
}

func openTable(cur realm, seats int, deposit, window int64) int {
	reset()
	testing.SetRealm(testing.NewUserRealm(alice))
	return OpenTable(cross(cur), "Back room", seats, deposit, window)
}

func bookAs(cur realm, who address, id int, send int64) int {
	testing.SetRealm(testing.NewUserRealm(who))
	testing.SetOriginSend(chain.Coins{chain.NewCoin("ugnot", send)})
	return Book(cross(cur), id)
}

func skipToDeadline(round, window int64) {
	for runtime.ChainHeight() < RoundDeadline(round, window) {
		testing.SkipHeights(1)
	}
}

func roundOf(t *testing.T, bookingID int) int64 {
	bk, ok := GetBooking(bookingID)
	if !ok {
		t.Fatalf("booking %d missing", bookingID)
	}
	return bk.Round
}

func balanceOf(a address) int64 {
	return banker.NewReadonlyBanker().GetCoin(a, "ugnot")
}

func contains(s, sub string) bool {
	for i := 0; i+len(sub) <= len(s); i++ {
		if s[i:i+len(sub)] == sub {
			return true
		}
	}
	return false
}

func TestOpenAndBook(cur realm, t *testing.T) {
	id := openTable(cur, 2, 100, 100)
	if id != 1 {
		t.Fatalf("first table id = %d, want 1", id)
	}
	fundRealm(1000)
	b := bookAs(cur, bob, id, 100)
	if b != 1 {
		t.Fatalf("first booking id = %d, want 1", b)
	}
	round := roundOf(t, b)
	if got := EscrowBalance(id, round); got != 100 {
		t.Fatalf("round escrow = %d, want 100", got)
	}
	if got := RoundAddress(id, round); got != chain.DerivePkgSubAddr(pkgPath, "round/1/"+strconv.FormatInt(round, 10)) {
		t.Fatalf("RoundAddress disagrees with DerivePkgSubAddr")
	}
	bk, _ := GetBooking(b)
	if bk.Guest != bob || bk.Deposit != 100 || bk.Checked || bk.Settled {
		t.Fatalf("unexpected booking: %+v", bk)
	}
}

func TestBookRequiresExactDeposit(cur realm, t *testing.T) {
	id := openTable(cur, 2, 100, 100)
	fundRealm(1000)
	testing.SetRealm(testing.NewUserRealm(bob))
	testing.SetOriginSend(chain.Coins{chain.NewCoin("ugnot", 99)})
	uassert.AbortsContains(t, cur, "send exactly", func() { Book(cross(cur), id) })
	testing.SetOriginSend(chain.Coins{chain.NewCoin("ugnot", 101)})
	uassert.AbortsContains(t, cur, "send exactly", func() { Book(cross(cur), id) })
	if BookingCount() != 0 {
		t.Fatalf("failed books must not persist, got %d", BookingCount())
	}
}

func TestSeatLimit(cur realm, t *testing.T) {
	id := openTable(cur, 1, 100, 100)
	fundRealm(1000)
	bookAs(cur, bob, id, 100)
	testing.SetRealm(testing.NewUserRealm(carol))
	testing.SetOriginSend(chain.Coins{chain.NewCoin("ugnot", 100)})
	uassert.AbortsContains(t, cur, "no seats left", func() { Book(cross(cur), id) })
}

func TestCheckIn(cur realm, t *testing.T) {
	id := openTable(cur, 2, 100, 100000)
	fundRealm(1000)
	b := bookAs(cur, bob, id, 100)
	testing.SetRealm(testing.NewUserRealm(carol))
	uassert.AbortsContains(t, cur, "only the guest", func() { CheckIn(cross(cur), b) })
	testing.SetRealm(testing.NewUserRealm(bob))
	CheckIn(cross(cur), b)
	uassert.AbortsContains(t, cur, "already checked in", func() { CheckIn(cross(cur), b) })
	if bk, _ := GetBooking(b); !bk.Checked {
		t.Fatalf("booking should be checked in")
	}
}

func TestCheckInAfterDeadline(cur realm, t *testing.T) {
	id := openTable(cur, 2, 100, 1)
	fundRealm(1000)
	b := bookAs(cur, bob, id, 100)
	round := roundOf(t, b)
	skipToDeadline(round, 1)
	testing.SetRealm(testing.NewUserRealm(bob))
	uassert.AbortsContains(t, cur, "check-in window is closed", func() { CheckIn(cross(cur), b) })
	// Sanity: the booking is for the round that just ended.
	if round > CurrentRound(1) {
		t.Fatalf("round %d is in the future", round)
	}
}

func TestCloseRoundSplitsPot(cur realm, t *testing.T) {
	id := openTable(cur, 5, 100, 1)
	fundRealm(1000)
	b1 := bookAs(cur, bob, id, 100)
	b2 := bookAs(cur, carol, id, 100)
	bookAs(cur, alice, id, 100) // alice never checks in
	testing.SetRealm(testing.NewUserRealm(bob))
	CheckIn(cross(cur), b1)
	testing.SetRealm(testing.NewUserRealm(carol))
	CheckIn(cross(cur), b2)
	round := roundOf(t, b1)
	skipToDeadline(round, 1)
	before := balanceOf(bob)
	CloseRound(cross(cur), id, round)
	// Pot 100 split two ways: 50 each, plus the 100 deposit back.
	if got := balanceOf(bob) - before; got != 150 {
		t.Fatalf("bob payout = %d, want 150", got)
	}
	if got := EscrowBalance(id, round); got != 0 {
		t.Fatalf("escrow after close = %d, want 0", got)
	}
	uassert.AbortsContains(t, cur, "round already closed", func() { CloseRound(cross(cur), id, round) })
}

func TestCloseRoundNoShowsGoToHost(cur realm, t *testing.T) {
	id := openTable(cur, 5, 100, 1)
	fundRealm(1000)
	b := bookAs(cur, bob, id, 100)
	round := roundOf(t, b)
	skipToDeadline(round, 1)
	before := balanceOf(alice)
	CloseRound(cross(cur), id, round)
	if got := balanceOf(alice) - before; got != 100 {
		t.Fatalf("host payout = %d, want 100", got)
	}
}

func TestCloseRoundEarlyFails(cur realm, t *testing.T) {
	id := openTable(cur, 2, 100, 100000)
	fundRealm(1000)
	b := bookAs(cur, bob, id, 100)
	uassert.AbortsContains(t, cur, "round is still open", func() { CloseRound(cross(cur), id, roundOf(t, b)) })
}

func TestFreeTable(cur realm, t *testing.T) {
	id := openTable(cur, 2, 0, 1)
	b := bookAs(cur, bob, id, 0)
	round := roundOf(t, b)
	skipToDeadline(round, 1)
	CloseRound(cross(cur), id, round)
	if bk, _ := GetBooking(b); !bk.Settled {
		t.Fatalf("free booking should settle")
	}
}

func TestRender(cur realm, t *testing.T) {
	id := openTable(cur, 2, 1500000, 100000)
	fundRealm(2000000)
	bookAs(cur, bob, id, 1500000)
	home := Render("")
	if !contains(home, "Stool") || !contains(home, "Back room") {
		t.Fatalf("home render missing table:\n%s", home)
	}
	tbl := Render("t/1")
	if !contains(tbl, "Book a seat") || !contains(tbl, "Escrow address") {
		t.Fatalf("table render missing escrow or form:\n%s", tbl)
	}
	if !contains(Render("b/1"), "Check in") {
		t.Fatalf("booking render missing check-in form")
	}
	rpath := "round/1/" + strconv.FormatInt(roundOf(t, 1), 10)
	if !contains(Render(rpath), "Escrow balance") {
		t.Fatalf("round render missing balance")
	}
	if !contains(Render("t/999"), "404") {
		t.Fatalf("unknown table should 404")
	}
	if !contains(Render("b/999"), "404") {
		t.Fatalf("unknown booking should 404")
	}
}

func TestGuards(cur realm, t *testing.T) {
	id := openTable(cur, 2, 100, 100)
	testing.SetRealm(testing.NewUserRealm(bob))
	uassert.AbortsContains(t, cur, "only the host", func() { CloseTable(cross(cur), id) })
	testing.SetRealm(testing.NewUserRealm(alice))
	CloseTable(cross(cur), id)
	uassert.AbortsContains(t, cur, "table is closed", func() { Book(cross(cur), id) })
	uassert.PanicsContains(t, cur, "no such table", func() { mustTable(99) })
}

func expectedEscrow(tableID int, round int64) int64 {
	var want int64
	for _, id := range RoundBookings(tableID, round) {
		bk, _ := GetBooking(id)
		want += bk.Deposit
	}
	return want
}

func TestRoundBoundaryCheckInWindow(cur realm, t *testing.T) {
	id := openTable(cur, 2, 100, 10)
	fundRealm(1000)
	testing.SkipHeights(9)
	h := runtime.ChainHeight()
	b := bookAs(cur, bob, id, 100)
	late := bookAs(cur, carol, id, 100)
	round := roundOf(t, b)
	if deadline := RoundDeadline(round, 10); deadline-h < 10 {
		t.Fatalf("booking at height %d has only %d blocks to check in", h, deadline-h)
	}
	testing.SetRealm(testing.NewUserRealm(bob))
	CheckIn(cross(cur), b)
	skipToDeadline(round, 10)
	testing.SetRealm(testing.NewUserRealm(carol))
	uassert.AbortsContains(t, cur, "check-in window is closed", func() { CheckIn(cross(cur), late) })
}

func TestTwoRoundsOpenAtOnce(cur realm, t *testing.T) {
	id := openTable(cur, 3, 100, 10)
	fundRealm(1000)
	b1 := bookAs(cur, bob, id, 100)
	r1 := roundOf(t, b1)
	testing.SetRealm(testing.NewUserRealm(bob))
	CheckIn(cross(cur), b1)
	testing.SkipHeights(10)
	b2 := bookAs(cur, bob, id, 100)
	r2 := roundOf(t, b2)
	if r2 != r1+1 {
		t.Fatalf("rounds = %d, %d; want consecutive", r1, r2)
	}
	skipToDeadline(r1, 10)
	CloseRound(cross(cur), id, r1)
	if bk, _ := GetBooking(b2); bk.Settled || bk.Checked {
		t.Fatalf("settling round %d changed booking in round %d", r1, r2)
	}
	if got := EscrowBalance(id, r2); got != 100 {
		t.Fatalf("round %d escrow = %d, want 100", r2, got)
	}
}
