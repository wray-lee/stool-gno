package stool

import (
	"strconv"
	"strings"

	"gno.land/p/nt/markdown/sanitize/v0"
)

// webPath is the gnoweb path of this realm, the part after /r/.
var webPath = strings.TrimPrefix(pkgPath, "gno.land/r/")

// Render shows the board. "/t/<id>" is one table, "/b/<id>" one booking,
// "/round/<table>/<round>" one round's escrow; anything else is the board.
func Render(path string) string {
	path, _, _ = strings.Cut(path, "?")
	switch {
	case strings.HasPrefix(path, "t/"):
		return renderTable(path[len("t/"):])
	case strings.HasPrefix(path, "b/"):
		return renderBooking(path[len("b/"):])
	case strings.HasPrefix(path, "round/"):
		return renderRound(path[len("round/"):])
	}
	return renderHome()
}

func renderHome() string {
	var b strings.Builder
	b.WriteString("# Stool\n\n")
	b.WriteString("A reservation board with a no-show deposit for the tavern's back room, and for\n")
	b.WriteString("anything else that needs a headcount. A host opens a table and sets a deposit per\n")
	b.WriteString("seat. A guest books a seat in the next round and pays it. Check in before the\n")
	b.WriteString("round ends and the deposit comes back; do not, and it is split among the guests\n")
	b.WriteString("who did. Each round's coins sit at their own derived address, so anyone can\n")
	b.WriteString("audit a round without trusting this page.\n\n")
	b.WriteString("Read the source before you send coins: `stool.gno` and `render.gno`.\n\n")

	b.WriteString("## Open tables\n\n")
	if tables.Size() == 0 {
		b.WriteString("No tables yet. Be the first host.\n")
	}
	b.WriteString("| # | Table | Host | Seats left | Deposit | Round |\n")
	b.WriteString("|---|---|---|---:|---:|---|\n")
	tables.Iterate("", "", func(key string, value any) bool {
		t := value.(*Table)
		if !t.Open {
			return false
		}
		id := keyInt(key)
		round := CurrentRound(t.Window) + 1
		left := t.Seats - occupancyAt(id, round)
		if left < 0 {
			left = 0
		}
		b.WriteString("| " + strconv.Itoa(id) +
			" | [" + sanitize.TableCell(t.Name) + "](/r/" + webPath + ":t/" + strconv.Itoa(id) + ")" +
			" | " + shortAddr(t.Host) +
			" | " + strconv.Itoa(left) + "/" + strconv.Itoa(t.Seats) +
			" | " + gnot(t.Deposit) +
			" | " + strconv.FormatInt(round, 10) + ", ends at " + strconv.FormatInt(RoundDeadline(round, t.Window), 10) +
			" |\n")
		return false
	})
	b.WriteString("\nA form only prefills a transaction; your wallet still shows what you sign.\n")
	return b.String()
}

func renderTable(raw string) string {
	id, err := strconv.Atoi(raw)
	if err != nil {
		return "404: bad table id\n"
	}
	v := tables.Get(pad(id))
	if v == nil {
		return "404: no such table\n"
	}
	t := v.(*Table)
	round := CurrentRound(t.Window) + 1
	left := t.Seats - occupancyAt(id, round)

	var b strings.Builder
	b.WriteString("# " + sanitize.InlineText(t.Name) + "\n\n")
	b.WriteString("| | |\n|---|---|\n")
	b.WriteString("| Host | " + shortAddr(t.Host) + " |\n")
	b.WriteString("| Status | " + map[bool]string{true: "open", false: "closed"}[t.Open] + " |\n")
	b.WriteString("| Taking bookings for round | " + strconv.FormatInt(round, 10) + ", check-in closes at block " + strconv.FormatInt(RoundDeadline(round, t.Window), 10) + " |\n")
	b.WriteString("| Round running now | " + strconv.FormatInt(round-1, 10) + " |\n")
	b.WriteString("| Seats left | " + strconv.Itoa(left) + " of " + strconv.Itoa(t.Seats) + " |\n")
	b.WriteString("| Deposit | " + gnot(t.Deposit) + " per seat |\n")
	b.WriteString("| Escrow address | `" + RoundAddress(id, round).String() + "` |\n")
	b.WriteString("| Escrow balance | " + gnot(EscrowBalance(id, round)) + " |\n\n")

	if t.Open {
		b.WriteString("## Book a seat\n\n")
		b.WriteString("<gno-form exec=\"Book\">\n")
		b.WriteString("  <gno-input name=\"tableID\" type=\"number\" value=\"" + strconv.Itoa(id) + "\" readonly=\"true\" />\n")
		b.WriteString("</gno-form>\n\n")
		b.WriteString("The call must carry exactly " + gnot(t.Deposit) + " as the transaction send.\n")
		b.WriteString("With gnokey: `gnokey maketx call -pkgpath " + pkgPath + " -func Book -args " + strconv.Itoa(id) +
			" -send " + strconv.FormatInt(t.Deposit, 10) + "ugnot ...`.\n\n")
	}

	b.WriteString("## Round " + strconv.FormatInt(round, 10) + " (taking bookings)\n\n")
	b.WriteString(renderRoundRows(id, round))
	if round-1 >= 1 {
		b.WriteString("\n## Round " + strconv.FormatInt(round-1, 10) + " (running)\n\n")
		b.WriteString(renderRoundRows(id, round-1))
	}

	b.WriteString("\n## Earlier rounds\n\n")
	shown := 0
	for r := round - 2; r >= 1 && shown < 6; r-- {
		if !closedAt(id, r) {
			continue
		}
		b.WriteString("- [round " + strconv.FormatInt(r, 10) + "](/r/" + webPath + ":round/" + strconv.Itoa(id) + "/" + strconv.FormatInt(r, 10) + ")\n")
		shown++
	}
	if shown == 0 {
		b.WriteString("No settled rounds yet.\n")
	}
	return b.String()
}

func renderRoundRows(tableID int, round int64) string {
	ids := RoundBookings(tableID, round)
	var b strings.Builder
	if len(ids) == 0 {
		b.WriteString("Nobody has booked this round yet.\n")
		return b.String()
	}
	b.WriteString("| Booking | Guest | Deposit | Checked in |\n|---|---|---:|---|\n")
	for _, id := range ids {
		bk := mustBooking(id)
		who := shortAddr(bk.Guest)
		if bk.Settled {
			who = "settled"
		}
		b.WriteString("| [#" + strconv.Itoa(id) + "](/r/" + webPath + ":b/" + strconv.Itoa(id) + ") | " + who +
			" | " + gnot(bk.Deposit) + " | " + map[bool]string{true: "yes", false: "no"}[bk.Checked] + " |\n")
	}
	return b.String()
}

func renderBooking(raw string) string {
	id, err := strconv.Atoi(raw)
	if err != nil {
		return "404: bad booking id\n"
	}
	v := books.Get(pad(id))
	if v == nil {
		return "404: no such booking\n"
	}
	bk := v.(*Booking)
	t := mustTable(bk.Table)
	var b strings.Builder
	b.WriteString("# Booking #" + strconv.Itoa(id) + "\n\n")
	b.WriteString("| | |\n|---|---|\n")
	b.WriteString("| Table | [" + sanitize.TableCell(t.Name) + "](/r/" + webPath + ":t/" + strconv.Itoa(bk.Table) + ") |\n")
	b.WriteString("| Round | " + strconv.FormatInt(bk.Round, 10) + ", ends at block " + strconv.FormatInt(RoundDeadline(bk.Round, t.Window), 10) + " |\n")
	b.WriteString("| Deposit | " + gnot(bk.Deposit) + " |\n")
	b.WriteString("| Checked in | " + map[bool]string{true: "yes", false: "no"}[bk.Checked] + " |\n")
	b.WriteString("| Settled | " + map[bool]string{true: "yes", false: "no"}[bk.Settled] + " |\n")
	if !bk.Checked && !bk.Settled {
		b.WriteString("\n## Check in\n\n")
		b.WriteString("<gno-form exec=\"CheckIn\">\n")
		b.WriteString("  <gno-input name=\"bookingID\" type=\"number\" value=\"" + strconv.Itoa(id) + "\" readonly=\"true\" />\n")
		b.WriteString("</gno-form>\n")
	}
	return b.String()
}

func renderRound(raw string) string {
	parts := strings.Split(raw, "/")
	if len(parts) != 2 {
		return "404: expected round/<table>/<round>\n"
	}
	id, err1 := strconv.Atoi(parts[0])
	round, err2 := strconv.ParseInt(parts[1], 10, 64)
	if err1 != nil || err2 != nil || round < 1 {
		return "404: bad round\n"
	}
	v := tables.Get(pad(id))
	if v == nil {
		return "404: no such table\n"
	}
	t := v.(*Table)
	addr := RoundAddress(id, round)
	bal := EscrowBalance(id, round)

	var b strings.Builder
	b.WriteString("# Round " + strconv.FormatInt(round, 10) + " of " + sanitize.InlineText(t.Name) + "\n\n")
	b.WriteString("| | |\n|---|---|\n")
	b.WriteString("| Ended at block | " + strconv.FormatInt(RoundDeadline(round, t.Window), 10) + " |\n")
	b.WriteString("| Escrow address | `" + addr.String() + "` |\n")
	b.WriteString("| Escrow balance | " + gnot(bal) + " |\n")
	b.WriteString("| Closed | " + map[bool]string{true: "yes", false: "no"}[closedAt(id, round)] + " |\n\n")
	b.WriteString("The escrow address is `chain.DerivePkgSubAddr(\"" + pkgPath + "\", \"round/" + strconv.Itoa(id) + "/" + strconv.FormatInt(round, 10) + "\")`.\n")
	b.WriteString("Anyone can compute it and read its balance; it is not a number the realm reports about itself.\n\n")
	b.WriteString(renderRoundRows(id, round))
	return b.String()
}

func closedAt(tableID int, round int64) bool {
	_, done := closed.Get(roundKey(tableID, round)).(bool)
	return done
}

func occupancyAt(tableID int, round int64) int {
	n, _ := occupancy.Get(roundKey(tableID, round)).(int)
	return n
}

func keyInt(key string) int {
	n, _ := strconv.Atoi(key)
	return n
}

func shortAddr(a address) string {
	s := a.String()
	if len(s) <= 12 {
		return "`" + s + "`"
	}
	return "`" + s[:6] + "…" + s[len(s)-4:] + "`"
}

func gnot(ugnot int64) string {
	if ugnot == 0 {
		return "0"
	}
	whole := ugnot / 1000000
	frac := ugnot % 1000000
	if frac == 0 {
		return strconv.FormatInt(whole, 10) + " GNOT"
	}
	f := strconv.FormatInt(frac+1000000, 10)[1:]
	f = strings.TrimRight(f, "0")
	return strconv.FormatInt(whole, 10) + "." + f + " GNOT"
}
