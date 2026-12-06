# Stool Tavern

**One-line pitch:** A reservation board with no-show deposits and per-round escrow, built as a Gno.land realm.

## Description

Stool Tavern turns a table reservation into a small, inspectable money flow. A host opens a table with a seat count, deposit, and block-based round length. Guests book the next round and attach the exact deposit. During the round, each guest can check in once. After the deadline, anyone can settle: checked-in guests receive their deposits back and split the no-show deposits; if nobody checks in, the host receives the pot.

The core design choice is that every (table, round) keeps its coins at its own derived address using `chain.DerivePkgSubAddr(realmPath, "round/<table>/<round>")`. Settlement uses `cur.Sub` and a `BankerTypeRealmSend` banker bound to that address. This makes each round's escrow independently auditable from the bank module rather than a pooled balance hidden inside the realm.

The native Gnoweb UI provides a board, table seat map, booking commands, receipts, settlement, and direct links to each round's escrow. Native Gnoweb status is refresh-based; the auto-updating live view is in `stoolctl`. A small Go CLI, `stoolctl`, supports the same flow with `gnokey`. The replayable local demo tests duplicate booking rejection, check-in timing, next-round isolation, actual escrow balances, settlement payouts, and zero balance after settlement.

![Stool Tavern flow](https://raw.githubusercontent.com/wray-lee/stool-gno/gh-pages/media/stool-flow.gif)

## Tech stack

- Gno realms and native Gnoweb rendering
- `chain.DerivePkgSubAddr` and per-round realm banking (`cur.Sub`, `BankerTypeRealmSend`)
- `gnokey` for signing, queries, and transactions
- Go CLI (`stoolctl`)
- Onyx testnet (onyx-1)

## Links

- Live Onyx Board (v0.3.0, stool3): https://onyx.testnets.gno.land/r/g1q85yhlphu3u04c9yurg6np6h3567wkxrcra5nt/stool3
- Table #1 (canonical settled demo): https://onyx.testnets.gno.land/r/g1q85yhlphu3u04c9yurg6np6h3567wkxrcra5nt/stool3:t/1
- Table #2 (Judge Sandbox, Free, 0 GNOT, 6 seats, 100 blocks): https://onyx.testnets.gno.land/r/g1q85yhlphu3u04c9yurg6np6h3567wkxrcra5nt/stool3:t/2
- Table #3 (Bar Counter, 1 GNOT, 4 seats, 60 blocks): https://onyx.testnets.gno.land/r/g1q85yhlphu3u04c9yurg6np6h3567wkxrcra5nt/stool3:t/3
- Settled Round 82033: https://onyx.testnets.gno.land/r/g1q85yhlphu3u04c9yurg6np6h3567wkxrcra5nt/stool3:round/1/82033
- Receipts: [host, won 4 GNOT](https://onyx.testnets.gno.land/r/g1q85yhlphu3u04c9yurg6np6h3567wkxrcra5nt/stool3:b/1), [guest, forfeited](https://onyx.testnets.gno.land/r/g1q85yhlphu3u04c9yurg6np6h3567wkxrcra5nt/stool3:b/2)
- GitHub: https://github.com/wray-lee/stool-gno
- Release v0.3.0: https://github.com/wray-lee/stool-gno/releases/tag/v0.3.0
- Demo page: https://blog.wray7.top/stool-gno/
- Demo video (YouTube, 2:56, narrated v0.3.0 cut, live run on table 5 round 82552): https://youtu.be/e7ZZS3zcIS4
- Same video as a direct MP4: https://blog.wray7.top/stool-gno/stool-demo-v3.mp4
- v2 realm: https://onyx.testnets.gno.land/r/g1q85yhlphu3u04c9yurg6np6h3567wkxrcra5nt/stool2
- v1 realm: https://onyx.testnets.gno.land/r/g1q85yhlphu3u04c9yurg6np6h3567wkxrcra5nt/stool

## Visual walkthrough

| View | Image |
|---|---|
| Live Board | ![Live Board](https://raw.githubusercontent.com/wray-lee/stool-gno/gh-pages/media/01-live-board.png) |
| Seat map and derived escrow | ![Seat map and escrow](https://raw.githubusercontent.com/wray-lee/stool-gno/gh-pages/media/02-seat-map-escrow.png) |
| Settled Round 82033 | ![Settled Round 82033](https://raw.githubusercontent.com/wray-lee/stool-gno/gh-pages/media/03-settled-round.png) |
| `stoolctl` live countdown and escrow audit | ![stoolctl live](https://raw.githubusercontent.com/wray-lee/stool-gno/gh-pages/media/04-stoolctl-live.png) |

## Demo evidence

Deployment tx: `bhS/4m+iEOp/tM2lhoj9ftguVFWvIevsseu1iN9xG60=` (height 1,640,548).

Table #1, round 82033: one checked in, one no-show. Every hash below was recomputed as SHA-256 of the decoded transaction bytes in `/block?height=...`.

| Step | Tx hash | Height |
|---|---|---:|
| addpkg (stool3) | `bhS/4m+iEOp/tM2lhoj9ftguVFWvIevsseu1iN9xG60=` | 1,640,548 |
| OpenTable (table 1) | `PPQ/+C8AyOENh4whdoiy83JIN0TzMRnScPAN8PCrgbs=` | 1,640,611 |
| Book (host, booking 1) | `gGOeAkeAiu9VK1ch+GVGL9oQHf1151qNyJ7h77s+B0Y=` | 1,640,624 |
| Book (guest, booking 2) | `hLuyPILv41Hy1W2QAeCcLYcdhxiDHq6n+CGDJ/XrRbg=` | 1,640,635 |
| CheckIn (host, booking 1) | `ivMDArJXyRyw0lALmK/I7Qm05FQkxNYcypToKItffF0=` | 1,640,641 |
| Fund guest gas | `rOZlYPoyVg/I0nBntgWHf81hW/RcDXTGZIkoCOCyaaU=` | 1,640,666 |
| CloseRound (table 1, round 82033) | `15FpUwixHPOzcFbaSsjoXJmw5Jt+9huiZNoAPuyYOsk=` | 1,640,671 |

Live board seeding, 2026-12-06, no redeploy:

| Step | Tx hash | Height |
|---|---|---:|
| OpenTable #2 (Judge Sandbox (Free)) | `SZNF2mAqzhGRm9Bxd2AXt44trYCp9/0Ua1eReEbuFF4=` | 1,649,911 |
| OpenTable #3 (Bar Counter) | `C0gQgjdYHr9thBKbibLLYqLkAloLppJpTIabezkKuVE=` | 1,649,913 |
| OpenTable #4 (Early Bird Tasting) | `Vro3fRwW3cfKwpzD2jhFVW4rCHQEda+GdB3CQJGKq/A=` | 1,649,915 |
| CloseTable #4 (Early Bird Tasting) | `KuJTVT/oCiLK+xYZDjztJvAcCbM/778owspqn4Lsgm0=` | 1,649,917 |

The derived escrow address for round 82033 was `g1nn56e9h7qgpstdmtdz8jgxa7g5wa585j5qkeef`. At height 1,640,669 it held `4,000,000 ugnot`, the host held `29,973,703 ugnot`, and the guest held `3,115,297 ugnot`. At height 1,640,671 the escrow was empty, the host held `33,973,703 ugnot` (+4,000,000), and the guest held `2,430,597 ugnot` after paying the close gas. The full two-key judge walkthrough is in the README.

## Test coverage and known limits

- `25` Gno realm tests passing (`(cd r/stool3 && gno test -v .)`) with `gno lint .` clean.
- `9` top-level Go CLI tests (`+ 9` subtests) passing (`go test -count=1 -v ./...`) with `go vet ./...` clean. Total: `25 + 9 = 34` tests passing.
- Offline `gnokey` v1.8.1 native-command regression (`./scripts/test-native-command.sh`) and local dev-chain replay (`./scripts/demo.sh`) passing end to end.
- Native Gnoweb pages show status at render time and need a refresh. `stoolctl live` provides the auto-updating countdown and escrow audit.
- The `:book/` Gnoweb action form prints a `gnokey` command instead of sending coins, because Gnoweb action forms do not support `-send coins` yet. `stoolctl book` sends the exact deposit.

## Mainnet roadmap

1. Keep `stool3` on Onyx as the immutable, audited testnet reference.
2. Deploy the same realm on mainnet with the same derived per-round escrow model.
3. Add a hosted faucet and a narrated demo before inviting real deposits.

## License

MIT.
