# 2-3 minute demo script

Record against a local gnodev node with three terminal panes (or one pane and
pauses), or against the deployed testnet realm. Timings are for a 5-block round
(~17 s); use `-window 3` (~10 s) if you want it tighter.

Setup before recording: `gnodev local .` is running, `stoolctl` is on
PATH, and the `host`, `guest` and `late` keys exist (`scripts/demo.sh`
creates them in `.demo-gnokey/`). Nobody has opened a table yet.

---

**0:00 - what it is.** Open `http://127.0.0.1:8888/r/g15f7sdzduxh5umchk433z275xz8gnw8lqmsa4te/stool`. "Stool is a
reservation board with a no-show deposit. A host opens a table, guests book a
seat and put money down, and the deposit comes back if they show up. The part
that makes it different is where the money sits: every round keeps its coins at
its own derived address, so you can audit the escrow without trusting the
realm."

**0:20 - open a table.** In the terminal:

    stoolctl open -key host -name "Back room" -seats 3 -deposit 2000000 -window 5

"Three seats, 2 GNOT a seat, rounds of five blocks. This is a real transaction."

Refresh the board. Point at the row: seats left, deposit, the round that is
taking bookings and the block it ends at, and the escrow address with its
balance.

**0:40 - book two seats.** Open `/r/g15f7sdzduxh5umchk433z275xz8gnw8lqmsa4te/stool:t/1`. Show the form and the
gnokey equivalent. Then:

    stoolctl book -key guest -id 1
    stoolctl book -key late  -id 1

"The CLI reads the deposit from chain state and sends exactly that. Two bookings,
4 GNOT at the round's escrow address."

    stoolctl escrow -id 1 -round 2

"Round 2, address `g1...`, 4 GNOT. That address is
`chain.DerivePkgSubAddr(pkgPath, "round/1/2")`; anyone can compute it.
Nothing in the realm stores a balance."

**1:05 - check in.** Open booking 1's receipt, show the check-in form, then:

    stoolctl checkin -key guest -id 1

"Guest checks in. The other guest does not."

**1:15 - settle.** Wait for the round to end (watch the table page; the round
moves on its own). Then:

    stoolctl close -key late -id 1 -round 2

"Anyone can close a finished round. The guest who came gets their 2 GNOT back
plus the no-show's 2 GNOT. The no-show gets nothing. The host got nothing,
because the pot goes to guests who showed up, not to the host."

    stoolctl escrow -id 1 -round 2
    stoolctl receipt -id 1
    stoolctl receipt -id 2

"Escrow is zero, both bookings are settled, and you can see which one checked
in."

**1:45 - the other branch.** Open a second table with a short round, book one
seat, do not check in, close it:

    stoolctl open  -key host -name "Corner" -seats 2 -deposit 1000000 -window 3
    stoolctl book  -key guest -id 2
    # wait for the round to end
    stoolctl close -key guest -id 2 -round 2

"Nobody came, so the pot goes to the host. Same rules, opposite outcome."

**2:05 - code.** Show `r/stool/stool.gno`. Point at three places:

- `Book`: the `IsUserCall` + exact `OriginSend` guard.
- `CloseRound`: `cur.Sub("round/...")`, then a `BankerTypeRealmSend`
  banker from the sub-token, so it can only spend that round's balance.
- `RoundAddress`: the derivation the whole design hangs on.

"Unit tests cover the branches, including the exact-deposit rejection, the
round boundary, duplicate bookings and the split. `gno test`."

**2:30 - end.** "The committed path is `gno.land/r/g15f7sdzduxh5umchk433z275xz8gnw8lqmsa4te/stool`, the owner's address namespace
on onyx-1. Source and the CLI are in the repo."

---

Things not to say: do not claim audited, do not claim mainnet, do not claim the
escrow is trustless in the sense of no code trust - it is auditable and the
spend authority is scoped, not magic.
