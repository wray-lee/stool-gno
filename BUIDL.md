# Stool Tavern

**One-line pitch:** A reservation board with no-show deposits and per-round escrow, built as a Gno.land realm.

## Description

Stool Tavern turns a table reservation into a small, inspectable money flow. A host opens a table with a seat count, deposit, and block-based round length. Guests book the next round and attach the exact deposit. During the round, each guest can check in once. After the deadline, anyone can settle: checked-in guests receive their deposits back and split the no-show deposits; if nobody checks in, the host receives the pot.

The core design choice is that every (table, round) keeps its coins at its own derived address using chain.DerivePkgSubAddr(realmPath, "round/<table>/<round>"). Settlement uses cur.Sub and a BankerTypeRealmSend banker bound to that address. This makes each round's escrow independently auditable from the bank module rather than a pooled balance hidden inside the realm.

The native Gnoweb UI provides a board, table seat map, booking commands, receipts, settlement, and direct links to each round's escrow. Native Gnoweb status is refresh-based; the auto-updating live view is in stoolctl. A small Go CLI, stoolctl, supports the same flow with gnokey. The replayable local demo tests duplicate booking rejection, check-in timing, next-round isolation, actual escrow balances, settlement payouts, and zero balance after settlement.

## Tech stack

- Gno realms and native Gnoweb rendering
- chain.DerivePkgSubAddr and per-round realm banking
- gnokey for signing, queries, and transactions
- Go CLI (stoolctl)
- Onyx testnet (onyx-1)

## Links

- Live realm (v0.3.0): https://onyx.testnets.gno.land/r/g1q85yhlphu3u04c9yurg6np6h3567wkxrcra5nt/stool3
- Demo table: https://onyx.testnets.gno.land/r/g1q85yhlphu3u04c9yurg6np6h3567wkxrcra5nt/stool3:t/1
- Settled round: https://onyx.testnets.gno.land/r/g1q85yhlphu3u04c9yurg6np6h3567wkxrcra5nt/stool3:round/1/82033
- GitHub: https://github.com/wray-lee/stool-gno
- Demo video: https://github.com/wray-lee/stool-gno/releases/tag/v0.2.0
- v2 realm: https://onyx.testnets.gno.land/r/g1q85yhlphu3u04c9yurg6np6h3567wkxrcra5nt/stool2
- v1 realm: https://onyx.testnets.gno.land/r/g1q85yhlphu3u04c9yurg6np6h3567wkxrcra5nt/stool

## Demo evidence

Deployment tx: bhS/4m+iEOp/tM2lhoj9ftguVFWvIevsseu1iN9xG60= (height 1,640,548)

The v0.3.0 demo opened table 1 with a 2 GNOT deposit and 20-block rounds, booked two seats in round 82033, checked in only the host, and settled after the check-in window at height 1,640,671. Escrow held 4,000,000 ugnot before settlement and 0 ugnot after. Booking #1 (host) was paid 4 GNOT on a 2 GNOT stake; booking #2 (guest) forfeited. The host balance moved from 29,973,703 to 33,973,703 ugnot over the settlement. Full transaction hashes, block-verified balances, and the two-key judge walkthrough are in the README.
