# Record a Stool Tavern demo

Use the pinned Gno checkout and CLI build in [README.md](README.md).
Start `./scripts/demo.sh` to run a private dev chain. It removes its
throwaway key directory and stops the node when it finishes.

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

For browser recording, keep a separate local `gnodev` instance running
after the script exits. Read the board URL from the recipe in the README.
A table link opens its reservation page, and each seat links to its receipt.
