#!/usr/bin/env bash
# End-to-end demo of the Stool realm on a local gnodev node.
#
#   ./scripts/demo.sh
#
# Needs gnodev, gnokey and stoolctl on PATH, or set GNODEV, GNOKEY, STOOLCTL.
# The script starts its own node on 127.0.0.1:26657, plays a host and two
# guests, and shuts the node down. Nothing here touches a remote chain.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
GNODEV="${GNODEV:-gnodev}"
GNOKEY="${GNOKEY:-gnokey}"
STOOLCTL="${STOOLCTL:-stoolctl}"
RPC=http://127.0.0.1:26657
TX="-chainid dev -remote $RPC"
# One source of truth: the realm declares its deployed path.
REALM=$(sed -n 's/^[[:space:]]*pkgPath = "\([^"]*\)".*/\1/p' "$ROOT/r/stool/stool.gno" | head -1)
[ -n "$REALM" ] || { echo "cannot read pkgPath from stool.gno"; exit 1; }
WINDOW=12

export GNOROOT="${GNOROOT:-$(go env GOMODCACHE)/github.com/gnolang/gno@$(go version -m "$GNODEV" | awk '$1=="mod"{print $3}')}"
KEYHOME="${KEYHOME:-$ROOT/.demo-gnokey}"
export HOME="$KEYHOME"

command -v "$GNODEV" >/dev/null || { echo "gnodev not on PATH"; exit 1; }
command -v "$GNOKEY" >/dev/null || { echo "gnokey not on PATH"; exit 1; }
command -v "$STOOLCTL" >/dev/null || { echo "stoolctl not on PATH (go build -o bin/stoolctl ./cmd/stoolctl)"; exit 1; }

# Three throwaway keys for the demo. They are test mnemonics, not secrets.
addkey() {
  name=$1
  mnemonic=$2
  if printf '\n' | "$GNOKEY" list 2>/dev/null | grep -q "^[0-9]*\. $name "; then return; fi
  printf '%s\n\n' "$mnemonic" | "$GNOKEY" add -recover -insecure-password-stdin -force "$name" >/dev/null 2>&1
}
addkey host  "legal winner thank year wave sausage worth useful legal winner thank year wave sausage worth useful legal winner thank year wave sausage worth title"
addkey guest "letter advice cage absurd amount doctor acoustic avoid letter advice cage absurd amount doctor acoustic avoid letter advice cage absurd amount doctor acoustic bless"
addkey late  "abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about"

LOG=$(mktemp)
"$GNODEV" local "$ROOT" --no-watch --interactive=false --node-rpc-listener 127.0.0.1:26657 \
  --no-replay -empty-blocks >"$LOG" 2>&1 &
NODE=$!
trap 'kill $NODE 2>/dev/null || true; wait $NODE 2>/dev/null || true; rm -f "$LOG"' EXIT

for _ in $(seq 1 60); do
  grep -q "node is ready" "$LOG" 2>/dev/null && break
  sleep 1
done
grep -q "node is ready" "$LOG" || { echo "node failed to start:"; cat "$LOG"; exit 1; }

step() { printf '\n\033[1m== %s ==\033[0m\n' "$*"; }
S="$STOOLCTL -remote $RPC -gnokey $GNOKEY"

step "Host opens a 3-seat table, 2 GNOT a seat, 12-block rounds"
$S open $TX -key host -name "Back room" -seats 3 -deposit 2000000 -window $WINDOW

step "Two guests book a seat (the CLI reads the deposit from chain state)"
# A round boundary between the two transactions would split the bookings.
# Retry the second one until both receipts report round 2.
$S book $TX -key guest -id 1
for _ in $(seq 1 30); do
  $S book $TX -key late -id 1 && break
  sleep 1
done
for id in 1 2; do
  r=$("$GNOKEY" query vm/qeval -data "$REALM.BookingRound($id)" -remote $RPC 2>/dev/null | sed -n 's/^data: (\([0-9]*\) int64)/\1/p')
  [ "$r" = 2 ] || { echo "booking $id landed in round $r, want 2"; exit 1; }
done

step "Where the money is: each round has its own derived escrow address"
ROUND=$("$GNOKEY" query vm/qeval -data "$REALM.CurrentRound($WINDOW)" -remote $RPC 2>/dev/null | sed -n 's/^data: (\([0-9]*\) int64)/\1/p')
BAL=$("$STOOLCTL" -remote $RPC escrow -id 1 -round 2 | sed -n 's/^balance //p')
[ "$BAL" = "4,000,000 ugnot" ] || { echo "escrow before settlement: $BAL"; exit 1; }
$S escrow -id 1 -round 2

step "One guest checks in; the other never does"
$S checkin $TX -key guest -id 1

step "Table page"
$S table -id 1 | sed -n '1,14p'

step "Wait for the round to end"
while :; do
  now=$("$GNOKEY" query vm/qeval -data "$REALM.CurrentRound($WINDOW)" -remote $RPC 2>/dev/null | sed -n 's/^data: (\([0-9]*\) int64)/\1/p')
  [ "$now" -gt 3 ] && break
  sleep 1
done

step "Anyone closes the round. The deposit returns to the guest who came; the no-show's deposit is their penalty."
$S close $TX -key late -id 1 -round 2
BAL=$("$STOOLCTL" -remote $RPC escrow -id 1 -round 2 | sed -n 's/^balance //p')
[ "$BAL" = "0 ugnot" ] || { echo "escrow after settlement: $BAL"; exit 1; }
$S escrow -id 1 -round 2

step "Receipts"
for i in 1 2; do $S receipt -id $i | sed -n '1,8p'; echo; done
