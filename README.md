# Stool Tavern

![Stool Tavern](brand/social.png)

A reservation board with a no-show deposit, for Gno.land.

**Quick jump:** [Live Board](https://onyx.testnets.gno.land/r/g1q85yhlphu3u04c9yurg6np6h3567wkxrcra5nt/stool3) | [Judge Sandbox (:t/2)](https://onyx.testnets.gno.land/r/g1q85yhlphu3u04c9yurg6np6h3567wkxrcra5nt/stool3:t/2) | [Settled Round 82033](https://onyx.testnets.gno.land/r/g1q85yhlphu3u04c9yurg6np6h3567wkxrcra5nt/stool3:round/1/82033) | [Demo & Video](https://blog.wray7.top/stool-gno/) | [Release v0.3.0](https://github.com/wray-lee/stool-gno/releases/tag/v0.3.0)

A host opens a *table*: a number of seats, a deposit per seat, and a round
length in blocks. A guest books a seat in the next round and pays the deposit.
Check in during that round and get the deposit back at settlement. Don't, and that
deposit is split among the guests of the same round who did check in. If nobody
checks in, the host takes the pot.

The point is the money model: **every (table, round) keeps its coins at its own
derived address**. The address is a pure function of the table id and the round:

`chain.DerivePkgSubAddr(realmPath, "round/<table>/<round>")`

The realm path comes from [r/stool3/gnomod.toml](r/stool3/gnomod.toml). Use
`stoolctl escrow -id <table> -round <round>` to see the address, then
`gnokey query bank/balances/<address> -remote "$RPC"` to read its balance
directly from the bank. Every round has independent escrow.

## Visual walkthrough

The loop below shows book -> check-in -> settle -> zero escrow. Each screenshot is from the live realm or the `stoolctl` client.

![Stool Tavern flow](https://blog.wray7.top/stool-gno/media/stool-flow.gif)

| View | Image |
|---|---|
| Live Board | ![Live Board](https://blog.wray7.top/stool-gno/media/01-live-board.png) |
| Seat map and derived escrow | ![Seat map and escrow](https://blog.wray7.top/stool-gno/media/02-seat-map-escrow.png) |
| Settled Round 82033 | ![Settled Round 82033](https://blog.wray7.top/stool-gno/media/03-settled-round.png) |
| `stoolctl` live countdown and escrow audit | ![stoolctl live](https://blog.wray7.top/stool-gno/media/04-stoolctl-live.png) |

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
or later. The pinned source revision for `v1.8.1` is
`296f29ac3a70e2110bdc84c0975aa43625b31132`.

```sh
git clone --depth 1 --branch v1.8.1 https://github.com/gnolang/gno ../gno-v1.8.1
export GNOROOT="$(cd ../gno-v1.8.1 && pwd)"
export PATH="$(go env GOPATH)/bin:$PATH"
(cd "$GNOROOT" && go install ./gnovm/cmd/gno ./gno.land/cmd/gnokey)
(cd "$GNOROOT/contribs/gnodev" && go install .)
go build -o bin/stoolctl ./cmd/stoolctl
(cd r/stool3 && gno test -v .)
go test ./...
./scripts/test-native-command.sh
./scripts/demo.sh
```

The demo runs a disposable local chain on ports 26657 and 8888. It books
two 2 GNOT seats in the same round, checks that duplicate and out-of-window
transactions are rejected, and verifies a 4 GNOT pot before settlement
and zero escrow afterward.

To browse your own local node, run this from the same directory after
the demo exits.

```sh
gnodev local ./r/stool3 --no-watch --interactive=false --empty-blocks
```

In a second terminal, get the board URL from the manifest.

```sh
REALM=$(sed -n 's/^module = "\([^"]*\)"$/\1/p' r/stool3/gnomod.toml)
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

By default, write commands let gnokey read the password from the terminal without echo. Add `-password-stdin` only when deliberately piping a password on stdin (for automation or an empty-password key).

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

The current realm is **stool3** on Onyx (deployment tx
`bhS/4m+iEOp/tM2lhoj9ftguVFWvIevsseu1iN9xG60=`, height 1,640,548). Package
status is `live`; Onyx package review enabled it after a short pending period.
The native Reserve command was checked with the pinned gnokey using
`-broadcast=false`.

- **Live Onyx Board:** https://onyx.testnets.gno.land/r/g1q85yhlphu3u04c9yurg6np6h3567wkxrcra5nt/stool3
- **Table #1 (canonical settled demo):** https://onyx.testnets.gno.land/r/g1q85yhlphu3u04c9yurg6np6h3567wkxrcra5nt/stool3:t/1
- **Table #2 (Judge Sandbox — Free, 0 GNOT, 6 seats, 100-block window):** https://onyx.testnets.gno.land/r/g1q85yhlphu3u04c9yurg6np6h3567wkxrcra5nt/stool3:t/2
- **Table #3 (Bar Counter — 1 GNOT, 4 seats, 60-block window):** https://onyx.testnets.gno.land/r/g1q85yhlphu3u04c9yurg6np6h3567wkxrcra5nt/stool3:t/3
- **Settled Round 82033:** https://onyx.testnets.gno.land/r/g1q85yhlphu3u04c9yurg6np6h3567wkxrcra5nt/stool3:round/1/82033
- **Receipts:** [Booking #1 (host, won 4 GNOT)](https://onyx.testnets.gno.land/r/g1q85yhlphu3u04c9yurg6np6h3567wkxrcra5nt/stool3:b/1), [Booking #2 (guest, forfeited)](https://onyx.testnets.gno.land/r/g1q85yhlphu3u04c9yurg6np6h3567wkxrcra5nt/stool3:b/2)
- **Demo page:** https://blog.wray7.top/stool-gno/
- **Demo video:** https://blog.wray7.top/stool-gno/ (direct MP4: [stool-demo-v2.mp4](https://blog.wray7.top/stool-gno/stool-demo-v2.mp4); the published MP4 shows the identical stool2 flow; a narrated v3 cut will be linked via YouTube once uploaded)
- **Latest release (v0.3.0):** https://github.com/wray-lee/stool-gno/releases/tag/v0.3.0

Table #4 (Early Bird Tasting, 2 seats, 0 GNOT, 20-block window) was opened
and closed on the same board. The live board was seeded on 2026-12-06 with
zero redeploy; its verified transaction hashes are in the table below.

The original v0.1.0 realm remains live at https://onyx.testnets.gno.land/r/g1q85yhlphu3u04c9yurg6np6h3567wkxrcra5nt/stool (v1), and v0.2.0 remains at https://onyx.testnets.gno.land/r/g1q85yhlphu3u04c9yurg6np6h3567wkxrcra5nt/stool2 (v2). Both are immutable and still readable.

## How judges can try it

Open table 1 and round 82033, then both receipts. The round's check-in window
was blocks 1,640,640 through 1,640,659. Settlement landed at block **1,640,671**,
after the window: escrow held 4,000,000 ugnot before settlement and 0 ugnot after.
Booking #1 (the deployer, who checked in) was paid 4 GNOT on a 2 GNOT stake;
booking #2 (the guest, who did not check in) forfeited its deposit. The deployer
bank balance went from 29,973,703 ugnot at block 1,640,669 to 33,973,703 ugnot at
block 1,640,671. The guest key paid the close transaction's gas.

### Two-key walkthrough

Every write below names `-remote` and `-chainid`. Interactive writes use
gnokey's no-echo terminal prompt. `-password-stdin` is only for deliberate
piping, such as the empty-password guest key in automation. Use two funded Onyx
keys and put the table id printed by `open` into `TABLE`.

```sh
export RPC=https://rpc.onyx.testnets.gno.land:443
export CHAIN_ID=onyx-1
HOST_KEY=<host-key-name>
GUEST_KEY=<guest-key-name>

./bin/stoolctl board -remote "$RPC"

# Host opens the table. It prints TABLE ID: N.
./bin/stoolctl open -key "$HOST_KEY" -name "Judge table" -seats 2 -deposit 2000000 -window 20 -remote "$RPC" -chainid "$CHAIN_ID"
TABLE=<table-id>

# The first book prints BOOKING ID and round R. Save both.
./bin/stoolctl book -key "$HOST_KEY" -id "$TABLE" -remote "$RPC" -chainid "$CHAIN_ID"
HOST_BOOK=<booking-id>
ROUND=<round-printed-by-book>

# The second book pins the first book's round and aborts if it is stale.
./bin/stoolctl book -key "$GUEST_KEY" -id "$TABLE" -round "$ROUND" -remote "$RPC" -chainid "$CHAIN_ID"
GUEST_BOOK=<booking-id>

# Restart path: recover the round from the first booking, not the latest table.
ROUND=$(./bin/stoolctl receipt-id -id "$HOST_BOOK" -remote "$RPC" | awk '/ROUND:/ {print $2}')

# table shows the check-in block range for ROUND.
./bin/stoolctl table -id "$TABLE" -remote "$RPC"

# During that range only the host checks in.
./bin/stoolctl checkin -key "$HOST_KEY" -id "$HOST_BOOK" -remote "$RPC" -chainid "$CHAIN_ID"

# Wait until the current height is strictly greater than ROUND*20, then settle.
[ "$(curl -s "$RPC/status" | python3 -I -c 'import sys,json; print(json.load(sys.stdin)["result"]["sync_info"]["latest_block_height"])')" -gt "$((ROUND*20))" ]
./bin/stoolctl close -key "$GUEST_KEY" -id "$TABLE" -round "$ROUND" -remote "$RPC" -chainid "$CHAIN_ID"

# The host receipt says "won 4 GNOT"; the guest receipt says "forfeited".
./bin/stoolctl receipt -id "$HOST_BOOK" -remote "$RPC"
./bin/stoolctl receipt -id "$GUEST_BOOK" -remote "$RPC"
```

If the second book says `stale booking round`, the first booking's round has
ended. **Restart with a fresh table** and repeat both bookings; do not retry the
old round number. The old table's running round can still be checked in and
settled normally, or closed afterward. For an empty-password key in a
non-interactive script, add `-password-stdin` and pipe a blank line.

New Onyx accounts must also hold enough GNOT for the realm storage deposit and
transaction fees, not just the 2 GNOT seat deposit.

### Verified v0.3.0 transactions

Table 1, round 82033: one checked in, one no-show. Every hash below was
recomputed as SHA-256 of the decoded transaction bytes in `/block?height=...`.

| Step | Tx hash | Height |
|---|---|---:|
| addpkg (stool3) | `bhS/4m+iEOp/tM2lhoj9ftguVFWvIevsseu1iN9xG60=` | 1,640,548 |
| OpenTable (table 1) | `PPQ/+C8AyOENh4whdoiy83JIN0TzMRnScPAN8PCrgbs=` | 1,640,611 |
| Book (host, booking 1) | `5Inoht0JkVdf7nJAPKBnpqoPoa67TPrSYIMQ5C5zyTU=` | 1,640,623 |
| Book (guest, booking 2) | `gGOeAkeAiu9VK1ch+GVGL9oQHf1151qNyJ7h77s+B0Y=` | 1,640,624 |
| CheckIn (host, booking 1) | `hLuyPILv41Hy1W2QAeCcLYcdhxiDHq6n+CGDJ/XrRbg=` | 1,640,635 |
| Fund guest gas | `rOZlYPoyVg/I0nBntgWHf81hW/RcDXTGZIkoCOCyaaU=` | 1,640,666 |
| CloseRound (table 1, round 82033) | `15FpUwixHPOzcFbaSsjoXJmw5Jt+9huiZNoAPuyYOsk=` | 1,640,671 |
| OpenTable #2 (Judge Sandbox (Free)) | `SZNF2mAqzhGRm9Bxd2AXt44trYCp9/0Ua1eReEbuFF4=` | 1,649,911 |
| OpenTable #3 (Bar Counter) | `C0gQgjdYHr9thBKbibLLYqLkAloLppJpTIabezkKuVE=` | 1,649,913 |
| OpenTable #4 (Early Bird Tasting) | `Vro3fRwW3cfKwpzD2jhFVW4rCHQEda+GdB3CQJGKq/A=` | 1,649,915 |
| CloseTable #4 (Early Bird Tasting) | `KuJTVT/oCiLK+xYZDjztJvAcCbM/778owspqn4Lsgm0=` | 1,649,917 |

The derived escrow address for round 82033 was
`g1nn56e9h7qgpstdmtdz8jgxa7g5wa585j5qkeef`. At height 1,640,669 it held
`4000000ugnot`, the host held `29973703ugnot`, and the guest held
`3115297ugnot`. At height 1,640,671 the escrow was empty, the host held
`33973703ugnot` (+4,000,000), and the guest held `2430597ugnot` after paying
the close gas. Check package status with:

```sh
export RPC=https://rpc.onyx.testnets.gno.land:443
export REALM=gno.land/r/g1q85yhlphu3u04c9yurg6np6h3567wkxrcra5nt/stool3
gnokey query vm/qpkgmeta_json -data "$REALM" -remote "$RPC"
```

## Tests and limits

**Test coverage (verified 2026-12-06):** `25` Gno realm tests passing
(`(cd r/stool3 && gno test -v .)`, with `gno lint .` clean) plus `9`
top-level Go CLI tests (`+ 9` subtests) passing (`go test -count=1 -v
./...`, with `go vet ./...` clean). Total: `25 + 9 = 34` tests passing.
The offline `gnokey` v1.8.1 native-command regression
(`./scripts/test-native-command.sh`) and the local dev-chain replay
(`./scripts/demo.sh`) both pass end to end.

**Known limits:** Native Gnoweb pages show state at render time and need
a refresh. The `./bin/stoolctl live` view provides an auto-updating
countdown and escrow audit. The `:book/` Gnoweb action form prints a
verified `gnokey` command instead of sending coins, because Gnoweb
action forms do not support `-send coins` yet. `stoolctl book` sends
the exact deposit directly.

Realm tests cover the first and last check-in blocks, an expired booking,
duplicate bookings, next-round isolation, escrow balances and payouts,
table closure and refunds, and the bounded board. CLI tests cover deposit
response parsing, subcommand routing, stale-round rejection, and secure prompt
versus deliberate stdin. The native-command
regression runs the pinned gnokey with `-broadcast=false`.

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
