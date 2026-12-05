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

- Live realm: https://onyx.testnets.gno.land/r/g1q85yhlphu3u04c9yurg6np6h3567wkxrcra5nt/stool2
- Demo table: https://onyx.testnets.gno.land/r/g1q85yhlphu3u04c9yurg6np6h3567wkxrcra5nt/stool2:t/3
- Settled round: https://onyx.testnets.gno.land/r/g1q85yhlphu3u04c9yurg6np6h3567wkxrcra5nt/stool2:round/3/163944
- GitHub: https://github.com/wray-lee/stool-gno
- Demo video: https://github.com/wray-lee/stool-gno/releases/tag/v0.2.0
- v1 realm: https://onyx.testnets.gno.land/r/g1q85yhlphu3u04c9yurg6np6h3567wkxrcra5nt/stool

## Demo evidence

Deployment tx: XUnby4K640NeB1KeuRJ5L4WeDW1wjzQzf8AvDk/wL6Q= (height 1,638,969)

The live demo opened table 3 with a 2 GNOT deposit and 10-block rounds, booked two seats in round 163944, checked in only the host, and settled at height 1,639,442. Escrow held 4,000,000 ugnot before settlement and 0 ugnot after. Booking #4 (host) was paid 4 GNOT on a 2 GNOT stake; booking #5 (guest) forfeited. The host balance moved from 42,300,703 to 46,300,703 ugnot over the settlement. Full transaction hashes and the two-key judge walkthrough are in the README.
