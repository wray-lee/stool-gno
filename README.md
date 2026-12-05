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
`7kFRa3D8f/N/bdS8r4AwRmgFfA/woaPX2Cx1+AFZVv8=`, height 1,638,338).
Right after the broadcast the package was `inert` ("waiting for a package
approver to enable it"); Onyx package review then enabled it.

- **Board:** https://onyx.testnets.gno.land/r/g1q85yhlphu3u04c9yurg6np6h3567wkxrcra5nt/stool2
- **Demo table:** https://onyx.testnets.gno.land/r/g1q85yhlphu3u04c9yurg6np6h3567wkxrcra5nt/stool2:t/1
- **Round 81926:** https://onyx.testnets.gno.land/r/g1q85yhlphu3u04c9yurg6np6h3567wkxrcra5nt/stool2:round/1/81926
- **Receipts:** [host](https://onyx.testnets.gno.land/r/g1q85yhlphu3u04c9yurg6np6h3567wkxrcra5nt/stool2:b/1), [guest](https://onyx.testnets.gno.land/r/g1q85yhlphu3u04c9yurg6np6h3567wkxrcra5nt/stool2:b/2)

Demo video: https://github.com/wray-lee/stool-gno/releases/tag/v0.2.0

The original v0.1.0 realm remains live at https://onyx.testnets.gno.land/r/g1q85yhlphu3u04c9yurg6np6h3567wkxrcra5nt/stool (v1).

## How judges can try it

Open the demo table and inspect round 81926 and both receipts. The round settled
at block 1,638,524: the 4 GNOT escrow is empty and each checked-in guest received
2 GNOT. The host and guest addresses and all transactions are public.

To make your own table from the board, copy the generated gnokey command and
run it with a funded Onyx key. For a faster CLI flow, build `stoolctl` and use
your key with `-password-stdin`:

```sh
export RPC=https://rpc.onyx.testnets.gno.land:443
./bin/stoolctl open -key "$KEY" -name "Judge table" -seats 4 -deposit 2000000 -window 50 -remote "$RPC" -chainid onyx-1 -password-stdin
./bin/stoolctl board -remote "$RPC"
```

Then book from a second funded key using the table id printed by `open`.
Bookings target the next round; `table` shows its check-in block range.
Check in during that range with `checkin -key <guest-key> -id <booking-id>`,
then settle after the deadline with `close -key <key> -id <table-id> -round <round>`.
All write commands accept `-password-stdin`; omit it for an unprotected key.
New Onyx accounts must also hold enough GNOT for the realm storage deposit
(a few GNOT in this demo, not just the 2 GNOT seat deposit).

### Verified demo transactions

| Step | Tx hash | Height |
|---|---|---:|
| addpkg | `7kFRa3D8f/N/bdS8r4AwRmgFfA/woaPX2Cx1+AFZVv8=` | 1,638,338 |
| OpenTable | `hsbVzpH0NbHK4A44V2dfvqOMmA4e5j6v+frYLFWEgYM=` | 1,638,472 |
| Host Book | `+MHxIG888qqAWkZ/2W3QEW+WRQ0xhB/QW3HhaPbg6+o=` | 1,638,485 |
| Guest Book | `1jBGgwAHAHh2oEkLveS6StDWIw0G2mqs9JFhhkF71yo=` | 1,638,499 |
| Host CheckIn | `OpGPiLQJ69KNvqAuD3zZ57xBTv26ZKKinT8bz4gDhTE=` | 1,638,510 |
| Guest CheckIn | `53MbdygjA3uMPdlVZSmmtZxzA7Clf7FW0h+FJ2gUkSU=` | 1,638,511 |
| CloseRound | `9yrVW9GYDEr3ce8pABaK9pDiKm70uaFjImYPyqzpggw=` | 1,638,524 |

The derived escrow address for round 81926 was
`g1uexhj62l64l9yt9wl635q8863a4c5r2e58t9lk`. It held `4000000ugnot`
after both bookings and `0ugnot` after settlement. Check package status with:

```sh
gnokey query vm/qpkgmeta_json -data "$REALM" -remote "$RPC"
```

## Tests and limits

Realm tests cover the first and last check-in blocks, an expired booking,
duplicate bookings, next-round isolation, escrow balances and payouts,
table closure and refunds, and the bounded board. CLI tests cover deposit
response parsing and subcommand routing.

The board lists the newest 50 open tables and the newest 50 closed tables
independently, so newer closures cannot hide a table that is still open.
Direct links keep older tables and receipts accessible. Native Gnoweb pages
show the height at render time.
The live clock updates automatically. Settlement needs a transaction after the
deadline. The round page and booking receipts provide a path to it.

## License

MIT.
