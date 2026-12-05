# Stool Tavern

**One-line pitch:** A reservation board with no-show deposits and per-round escrow, built as a Gno.land realm.

## Description

Stool Tavern turns a table reservation into a small, inspectable money flow. A host opens a table with a seat count, deposit, and block-based round length. Guests book the next round and attach the exact deposit. During the round, each guest can check in once. After the deadline, anyone can settle: checked-in guests receive their deposits back and split the no-show deposits; if nobody checks in, the host receives the pot.

The core design choice is that every (table, round) keeps its coins at its own derived address using chain.DerivePkgSubAddr(realmPath, "round/<table>/<round>"). Settlement uses cur.Sub and a BankerTypeRealmSend banker bound to that address. This makes each round's escrow independently auditable from the bank module rather than a pooled balance hidden inside the realm.

The native Gnoweb UI provides a board, table seat map, booking commands, live round countdown, receipts, settlement, and direct links to each round's escrow. A small Go CLI, stoolctl, supports the same flow with gnokey. The replayable local demo tests duplicate booking rejection, check-in timing, next-round isolation, actual escrow balances, settlement payouts, and zero balance after settlement.

## Tech stack

- Gno realms and native Gnoweb rendering
- chain.DerivePkgSubAddr and per-round realm banking
- gnokey for signing, queries, and transactions
- Go CLI (stoolctl)
- Onyx testnet (onyx-1)

## Links

- Live realm: https://onyx.testnets.gno.land/r/g1q85yhlphu3u04c9yurg6np6h3567wkxrcra5nt/stool
- Demo table: https://onyx.testnets.gno.land/r/g1q85yhlphu3u04c9yurg6np6h3567wkxrcra5nt/stool:t/1
- Settled round: https://onyx.testnets.gno.land/r/g1q85yhlphu3u04c9yurg6np6h3567wkxrcra5nt/stool:round/1/81926
- GitHub: https://github.com/wray-lee/stool-gno
- Demo video: https://github.com/wray-lee/stool-gno/releases/tag/v0.1.0

## Demo evidence

Deployment tx: 7kFRa3D8f/N/bdS8r4AwRmgFfA/woaPX2Cx1+AFZVv8=

The live demo opened table 1 with a 2 GNOT deposit and 20-block rounds, booked two seats in round 81926, checked in both guests, and settled at height 1,638,524. Escrow held 4,000,000 ugnot before settlement and 0 ugnot after; each receipt shows a 2 GNOT win. Full transaction hashes and judge instructions are in the README.
