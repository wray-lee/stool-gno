# Record a Stool Tavern demo

Use the pinned Gno checkout and CLI build in [README.md](README.md).
Start `./scripts/demo.sh` to run a private dev chain. It removes its
throwaway key directory and stops the node when it finishes.

The local script and the live Onyx realm use different table settings;
both are verified and neither is a stale version of the other:

| Configuration | Seats | Deposit | Round window | Source |
|---|---:|---:|---:|---|
| Local `./scripts/demo.sh` (Back room) | 3 | 2 GNOT | 12 blocks | disposable local chain |
| Live Onyx Table #1, settled round 82033 | 2 | 2 GNOT | 20 blocks | `stool3` Judge round r6 |
| Live Onyx Table #2, Judge Sandbox (Free) | 6 | 0 GNOT | 100 blocks | `stool3` quick judge trials |

Local dev-chain steps:

1. Open a table with three stools, a 2 GNOT deposit and 12 blocks per
   round. The table shows seats available, when booking ends and when
   check-in starts.
2. Reserve two stools with separate guest keys. Show the seat map and
   the 4 GNOT at the derived round address. Each guest can book one
   seat per round.
3. At the round start, have one guest check in. Their receipt shows
   attendance and the block at which settlement opens.
4. When check-in closes, settle the round. The guest who attended gets
   the full 4 GNOT, the other seat forfeits its deposit, and the escrow
   is empty. If nobody checks in, the host receives the pot.

The live Table #1 settlement uses the same flow with 2 seats and 20-block
rounds; Table #2 has no deposit, so judges can try the flow without GNOT
escrow math. For browser recording, keep a separate local `gnodev` instance
running after the script exits. Read the board URL from the recipe in the
README. A table link opens its reservation page, and each seat links to
its receipt.
