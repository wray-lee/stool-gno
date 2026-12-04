# Stool

A reservation board with a no-show deposit, for Gno.land.

A host opens a *table*: a number of seats, a deposit per seat, and a round
length in blocks. A guest books a seat in the next round and pays the deposit.
Check in before the round ends and the deposit comes back. Don't, and that
deposit is split among the guests of the same round who did check in. If nobody
checks in, the host takes the pot.

The point is the money model: **every (table, round) keeps its coins at its own
derived address**. The address is a pure function of the table id and the round:

```
chain.DerivePkgSubAddr("gno.land/r/stool", "round/<table>/<round>")
```

Anyone can compute it off-chain, read its balance with a plain bank query, and
check it against the deposits booked for that round. Realm state holds no
balances at all, so "the escrow covers the bookings" is a fact you can verify
without trusting this realm's own getters. That is the part of Gno's
[realm sub-identities](https://github.com/gnolang/gno) (`cur.Sub`,
`chain.DerivePkgSubAddr`, v1.8.1+) that this project is built to show.

## Why it is worth using

- **For hosts:** a headcount you can rely on. A seat that is booked costs the
  guest real money if they vanish, and the penalty goes to the people who did
  show up, not to the host.
- **For guests:** the deposit is not a fee and the host cannot take it. On a
  no-show the other guests are paid directly; on a check-in the deposit comes
  back. The host only receives money when nobody came at all.
- **For anyone:** the escrow is auditable per round at a derived address, and
  settlement is permissionless: anyone can close a finished round.

## How it works

State is three AVL trees (`tables`, `books`, `roundIdx`) plus
an occupancy counter and a closed flag per round. No coin balance is stored.

| Call | Who | What |
|---|---|---|
| `OpenTable(name, seats, deposit, window)` | anyone | becomes host; seats 1..50, window 1..1000000 blocks |
| `CloseTable(id)` | host | stops new bookings; existing ones settle |
| `Book(id)` | anyone | books the next round; must send exactly `deposit` ugnot |
| `CheckIn(bookingID)` | the guest | marks attendance before the round ends |
| `CloseRound(id, round)` | anyone | after the round: refund checked-in guests + split the pot, or pay the host if nobody came |
| `RoundAddress(id, round)` / `EscrowBalance(id, round)` | read-only | the derived escrow address and its live balance |
| `GetTable` / `GetBooking` / `RoundBookings` | read-only | state, for clients and `vm/qeval_json` |

Payment is guarded the canonical way: `cur.Previous().IsUserCall()` plus an
exact `unsafe.OriginSend().amountOf("ugnot")` check. `CloseRound`
moves coins with a `BankerTypeRealmSend` banker built from the round's
sub-realm token, so it can only ever spend that round's own balance.

## Repo layout

```
r/stool/          the realm
  stool.gno       state and writes
  render.gno      gnoweb pages: board, table, booking receipt, round
  stool_test.gno  11 unit tests
cmd/stoolctl/     CLI client (reads + writes) built on gnokey
scripts/demo.sh   end-to-end demo on a local gnodev node
scripts/deploy.sh deploy recipe for a testnet (does not run here)
```

## Run it

Requirements: Go, and the `gno`, `gnodev` and `gnokey` binaries.
Build them from the `gnolang/gno` tree at the release the target chain runs
(onyx reports `v1.8.1-rc.1` at the time of writing; `cur.Sub` needs
v1.8.1 or later):

```sh
git clone https://github.com/gnolang/gno && cd gno
go install ./gnovm/cmd/gno ./contribs/gnodev ./gno.land/cmd/gnokey
```

Tests:

```sh
cd r/stool && gno test -v .        # or: gno test ./... from the repo root
```

Local node:

```sh
cd /path/to/stool
gnodev local . --no-watch --interactive=false
```

Then open `http://127.0.0.1:8888/r/stool` for the board, or drive it from a
terminal. The CLI reads the deposit from chain state, so `book` takes no
amount:

```sh
go build -o bin/stoolctl ./cmd/stoolctl
export PATH=$PWD/bin:$PATH

stoolctl open  -key host  -name "Back room" -seats 4 -deposit 2000000 -window 5
stoolctl book  -key guest -id 1
stoolctl escrow -id 1 -round 1
stoolctl checkin -key guest -id 1
# once the round has ended:
stoolctl close -key guest -id 1 -round 1
stoolctl table -id 1
```

On a non-default node add `-remote` and `-chainid`, e.g.
`stoolctl -remote https://rpc.onyx.testnets.gno.land:443 -chainid onyx-1 board`.

The whole flow, including a two-guest round and the split, runs by itself:

```sh
./scripts/demo.sh
```

## Deploy

`scripts/deploy.sh` builds the `addpkg` transaction; it is not run in this
repo. Two things to know before deploying:

1. **The path.** Deploy under your own namespace, e.g.
   `gno.land/r/<your-address>/stool`. Set `PKGPATH` and the matching
   `module` in `r/stool/gnomod.toml`.
2. **Parking.** Onyx and mainnet run the *inert* submission policy: the deploy
   parks the package and an approver enables it a few blocks later. A successful
   transaction is not a live realm yet; check `vm/qpkgmeta_json` for
   `status: live` before sharing the link.

```sh
KEY=<funded gnokey key> PKGPATH=gno.land/r/<you>/stool ./scripts/deploy.sh
```

## Tests

`gno test` covers: opening tables, exact-deposit rejection, seat limits,
check-in before and after the deadline, the split when some guests no-show, the
host payout when nobody shows, early close rejection, free tables, render
routes, and host-only close. The escrow address is checked against
`chain.DerivePkgSubAddr` directly, so a change in either derivation breaks
the test.

What tests do **not** cover: real fee accounting (`gno test` has no gas and
no real bank), a round close that runs out of gas mid-way (the whole transaction
reverts, which is the intended behaviour), and concurrent rounds of the same
table, which are independent by construction but not exercised.

## Limitations

- Round length is set in blocks, not wall-clock time. At about 3.3 s per block a
  5-block round is roughly 17 seconds; that is convenient for demos and short
  for anything else. Hosts pick their own window.
- There is no cancellation: a guest who books cannot withdraw; they can only
  check in. A cancel would need its own penalty rule, which this version leaves
  out rather than get wrong.
- A table or round that nobody closes stays open and keeps its escrow at the
  derived address forever. Settlement is permissionless, so anyone can fix it,
  but nothing does it automatically.
- The realm is unaudited. Read `stool.gno` before sending coins.

## License

MIT.
