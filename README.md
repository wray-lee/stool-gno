# Stool Tavern

A reservation board with a no-show deposit, for Gno.land.

A host opens a *table*: a number of seats, a deposit per seat, and a round
length in blocks. A guest books a seat in the next round and pays the deposit.
Check in during that round and get the deposit back at settlement. Don't, and that
deposit is split among the guests of the same round who did check in. If nobody
checks in, the host takes the pot.

The point is the money model: **every (table, round) keeps its coins at its own
derived address**. The address is a pure function of the table id and the round:

```
chain.DerivePkgSubAddr(realmPath, "round/<table>/<round>")
```

The realm path comes from [r/stool2/gnomod.toml](r/stool2/gnomod.toml). Use
`stoolctl escrow -id <table> -round <round>` to see the address, then
`gnokey query bank/balances/<address> -remote "$RPC"` to read its balance
directly from the bank. Every round has independent escrow.

## How it works

Round `r` with window `w` spans blocks `[(r−1)w, rw)`. A booking
always targets the next round, so every guest has a full `w` blocks for
check-in. For example, with `w = 500`, check-in for round 2 works from block
500 through 999. At block 1000, anyone can settle it.

| Call | Who | What |
|---|---|---|
| `OpenTable(name, seats, deposit, window)` | Host | Open a table with 1–50 seats and 1–1,000,000 blocks per round. Each host can have eight open tables. |
| `Book(tableID, expectedRound)` | Guest | Send the exact deposit in ugnot and reserve one seat in the next round. |
| `CheckIn(bookingID)` | The booking’s guest | Mark attendance during the booked round. |
| `CloseRound(tableID, round)` | Anyone | Settle after the deadline. Guests who checked in get their deposits back and share the no-show deposits. If nobody checked in, the host receives the pot. |
| `CloseTable(tableID)` | The host | Stop bookings and refund the upcoming round. The running round keeps its check-in window. |

Escrow uses `cur.Sub` and a `BankerTypeRealmSend` banker bound to
that round’s address. The replayable local demo verifies transfers against
actual on-chain balances on its dev chain.

## Run locally

From the repository root, install the pinned Gno release with Go 1.25.9
or later. The source revision for `v1.8.1-rc.1` is
`296f29ac3a70e2110bdc84c0975aa43625b31132`.

```sh
git clone --depth 1 --branch v1.8.1-rc.1 https://github.com/gnolang/gno ../gno-v1.8.1-rc.1
export GNOROOT="$(cd ../gno-v1.8.1-rc.1 && pwd)"
export PATH="$(go env GOPATH)/bin:$PATH"
(cd "$GNOROOT" && go install ./gnovm/cmd/gno ./gno.land/cmd/gnokey)
(cd "$GNOROOT/contribs/gnodev" && go install .)
go build -o bin/stoolctl ./cmd/stoolctl
(cd r/stool2 && gno test -v .)
go test ./...
./scripts/demo.sh
```

The demo runs a disposable local chain on ports 26657 and 8888. It books
two 2 GNOT seats in the same round, checks that duplicate and out-of-window
transactions are rejected, and verifies a 4 GNOT pot before settlement
and zero escrow afterward.

To browse your own local node, run this from the same directory after
the demo exits.

```sh
gnodev local ./r/stool2 --no-watch --interactive=false --empty-blocks
```

In a second terminal, get the board URL from the manifest.

```sh
REALM=$(sed -n 's/^module = "\([^"]*\)"$/\1/p' r/stool2/gnomod.toml)
printf '%s\n' "http://127.0.0.1:8888/${REALM#gno.land/}"
./bin/stoolctl board
```

The booking page gives you a transaction with the deposit filled in. Gas is
configurable everywhere: stoolctl writes accept `-gas-fee` (default
`1000000ugnot`) and `-gas-wanted` (default `300000000`), the booking-page
command honors `GAS_FEE`/`GAS_WANTED`, and `deploy.sh` reads the same
environment variables. A local 50-seat, 50-payout `CloseRound` used
127,509,959 gas; the 30,000,000 limit was too small. The fee is a declared
amount, not `gas-used × price`: keep the two settings consistent with the
target chain's minimum gas price.

For a protected key, add `-password-stdin` to write commands and pipe the password on stdin.

With a funded local key, `./bin/stoolctl book -id <table> -key <key>` also
looks up the deposit. Save the booking number to find its receipt and see when to
check in or settle.

For a live countdown, run `./bin/stoolctl live -id 1 -round 2` and open
the loopback URL it prints. The browser reads the selected round from the
node every two seconds. Use `-remote` to select another RPC.

## Onyx

The manifest uses a personal-address namespace. Onyx lets an unregistered
deployer use `gno.land/r/<their-address>/...`. To use a different funded
signer, change only `module` in the manifest and rebuild `stoolctl`. The
realm derives its address and links from its loaded path.

The fixed realm is live on Onyx (deployment tx
`XUnby4K640NeB1KeuRJ5L4WeDW1wjzQzf8AvDk/wL6Q=`, height 1,638,969). Package
status is `live`; Onyx package review enables a newly deployed realm.

- **Board:** https://onyx.testnets.gno.land/r/g1q85yhlphu3u04c9yurg6np6h3567wkxrcra5nt/stool2
- **Demo table:** https://onyx.testnets.gno.land/r/g1q85yhlphu3u04c9yurg6np6h3567wkxrcra5nt/stool2:t/3
- **Settled round 163944:** https://onyx.testnets.gno.land/r/g1q85yhlphu3u04c9yurg6np6h3567wkxrcra5nt/stool2:round/3/163944
- **Receipts:** [host, won 4 GNOT](https://onyx.testnets.gno.land/r/g1q85yhlphu3u04c9yurg6np6h3567wkxrcra5nt/stool2:b/4), [guest, forfeited](https://onyx.testnets.gno.land/r/g1q85yhlphu3u04c9yurg6np6h3567wkxrcra5nt/stool2:b/5)

Demo video: https://github.com/wray-lee/stool-gno/releases/tag/v0.2.0

The original v0.1.0 realm remains live at https://onyx.testnets.gno.land/r/g1q85yhlphu3u04c9yurg6np6h3567wkxrcra5nt/stool (v1).

## How judges can try it

Open table 3 and round 163944, then both receipts. The round settled at block
1,639,442: escrow held 4,000,000 ugnot after the two bookings and 0 ugnot after
settlement. Booking #4 (the host, who checked in) was paid 4 GNOT on a 2 GNOT
stake; booking #5 (the guest, who did not check in) forfeited its deposit. The
host's bank balance went from 42,300,703 ugnot at block 1,639,441 to 46,300,703
at block 1,639,443. The guest key paid the close transaction's gas.

### Two-key walkthrough

Every write below names `-remote`, `-chainid` and `-password-stdin`; the CLI
reads the password from the terminal prompt. Use two funded Onyx keys and put
the table id printed by `open` into `TABLE`. Use the booking ids printed by
`book` for `checkin`.

```sh
export RPC=https://rpc.onyx.testnets.gno.land:443
export CHAIN_ID=onyx-1
HOST_KEY=<host-key-name>
GUEST_KEY=<guest-key-name>

./bin/stoolctl board -remote "$RPC"

# Host opens the table. It prints TABLE ID: N.
./bin/stoolctl open -key "$HOST_KEY" -name "Judge table" -seats 2 -deposit 2000000 -window 20 -remote "$RPC" -chainid "$CHAIN_ID" -password-stdin
TABLE=<table-id>

# Both keys book the same round. Each prints BOOKING ID: M (round R).
./bin/stoolctl book -key "$HOST_KEY"  -id "$TABLE" -remote "$RPC" -chainid "$CHAIN_ID" -password-stdin
HOST_BOOK=<booking-id>
./bin/stoolctl book -key "$GUEST_KEY" -id "$TABLE" -remote "$RPC" -chainid "$CHAIN_ID" -password-stdin
GUEST_BOOK=<booking-id>
ROUND=<round-printed-by-book>

# `table` shows the check-in block range for ROUND.
./bin/stoolctl table -id "$TABLE" -remote "$RPC"

# During that range only the host checks in.
./bin/stoolctl checkin -key "$HOST_KEY" -id "$HOST_BOOK" -remote "$RPC" -chainid "$CHAIN_ID" -password-stdin

# Wait until the round's last block, then settle. Anyone may call close.
./bin/stoolctl close -key "$GUEST_KEY" -id "$TABLE" -round "$ROUND" -remote "$RPC" -chainid "$CHAIN_ID" -password-stdin

# The host receipt says "won 4 GNOT"; the guest receipt says "forfeited".
./bin/stoolctl receipt -id "$HOST_BOOK" -remote "$RPC"
./bin/stoolctl receipt -id "$GUEST_BOOK" -remote "$RPC"
```

For an unprotected key, still pass `-password-stdin` and press Enter at the
prompt. New Onyx accounts must also hold enough GNOT for the realm storage
deposit (a few GNOT in this demo, not just the 2 GNOT seat deposit).

### Verified demo transactions

Table 3, mixed attendance: one checked in, one no-show.

| Step | Tx hash | Height |
|---|---|---:|
| addpkg (stool2) | `XUnby4K640NeB1KeuRJ5L4WeDW1wjzQzf8AvDk/wL6Q=` | 1,638,969 |
| OpenTable (table 3) | `Ta+wQQ+ZDFKXxK/BG/aZpLwRkDYjglP3kbrcwAdkX0k=` | 1,639,423 |
| Book (host, booking 4) | `F0fwF/nyM+g0NoSMS/k+9ZCU38bRtkftSchx2BcfV58=` | 1,639,424 |
| Book (guest, booking 5) | `9dPukQVYwJywSDtDhRJjqA5fGLaSJzyk1tzQHFCK5J8=` | 1,639,425 |
| CheckIn (host, booking 4) | `wFmSWqmrGRa+dEaMJjH19htJuIu02dlw/OMPgDY9Io0=` | 1,639,431 |
| CloseRound (table 3, round 163944) | `lcSZKr5peCoHB3xD591K/oauiJnghH2z2ckISQ/OR/4=` | 1,639,442 |

The derived escrow address for round 163944 was
`g14u59adpa6ctlygn092m7q2vd5l7g7n6e50p8ea`. It held `4000000ugnot`
after both bookings and `0ugnot` after settlement. Booking 4 says
`won 4 GNOT`; booking 5 says `forfeited`. Balances at block height 1,639,441:
escrow `4000000ugnot`, host `42300703ugnot`, guest `4428597ugnot`.
At height 1,639,443: escrow empty, host `46300703ugnot` (+4,000,000),
guest `3846497ugnot` (the guest paid the close gas). Check package status with:

```sh
export RPC=https://rpc.onyx.testnets.gno.land:443
export REALM=gno.land/r/g1q85yhlphu3u04c9yurg6np6h3567wkxrcra5nt/stool2
gnokey query vm/qpkgmeta_json -data "$REALM" -remote "$RPC"
```

## Tests and limits

Realm tests cover the first and last check-in blocks, an expired booking,
duplicate bookings, next-round isolation, escrow balances and payouts,
table closure and refunds, and the bounded board. CLI tests cover deposit
response parsing and subcommand routing.

The board lists the newest 50 open tables and the newest 50 closed tables
independently, so newer closures cannot hide a table that is still open.
Both bundled clients pin the round they displayed, and `Book` aborts on a
stale round before moving the deposit. The round argument stays optional in
the deployed ABI so v1-style calls still work; a call that omits it books the
current next round. Direct links keep older tables and receipts accessible.
Native Gnoweb pages show the height at render time.
The live clock updates automatically. Settlement needs a transaction after the
deadline. The round page and booking receipts provide a path to it.

## License

MIT.
