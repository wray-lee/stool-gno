#!/usr/bin/env bash
# A private local chain. Heights advance on transactions, not a wall clock.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
GNODEV="${GNODEV:-gnodev}"
GNOKEY="${GNOKEY:-gnokey}"
STOOLCTL="${STOOLCTL:-$ROOT/bin/stoolctl}"
: "${GNOROOT:?set GNOROOT to the full Gno checkout as described in README.md}"
[[ -d "$GNOROOT/gnovm/stdlibs" && -d "$GNOROOT/examples" ]] || { echo "GNOROOT must contain gnovm/stdlibs and examples" >&2; exit 1; }
for bin in "$GNODEV" "$GNOKEY" "$STOOLCTL"; do command -v "$bin" >/dev/null || { echo "missing $bin (see README.md)" >&2; exit 1; }; done
REALM=$(sed -n 's/^module = "\([^"]*\)"$/\1/p' "$ROOT/r/stool3/gnomod.toml")
: "${REALM:?missing module in r/stool3/gnomod.toml}"
RPC=http://127.0.0.1:26657
WINDOW=12
WORK=$(mktemp -d)
NODE=''
cleanup() { if [[ -n "$NODE" ]]; then kill "$NODE" 2>/dev/null || :; wait "$NODE" 2>/dev/null || :; fi; rm -rf "$WORK"; }
trap cleanup EXIT
export STOOL_DEMO_GNOKEY="$GNOKEY" STOOL_DEMO_KEY_DIR="$WORK/keys"
mkdir -p "$STOOL_DEMO_KEY_DIR"
cat > "$WORK/gnokey" <<'KEYWRAPPER'
#!/usr/bin/env bash
exec "$STOOL_DEMO_GNOKEY" -home "$STOOL_DEMO_KEY_DIR" "$@"
KEYWRAPPER
chmod +x "$WORK/gnokey"
GNOKEY="$WORK/gnokey"
addkey() { printf '%s\n\n' "$2" | "$GNOKEY" add -recover -insecure-password-stdin "$1" >/dev/null 2>&1; }
addkey host  "legal winner thank year wave sausage worth useful legal winner thank year wave sausage worth useful legal winner thank year wave sausage worth title"
addkey guest "letter advice cage absurd amount doctor acoustic avoid letter advice cage absurd amount doctor acoustic avoid letter advice cage absurd amount doctor acoustic bless"
addkey late  "abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about"

"$GNODEV" local "$ROOT/r/stool3" --no-watch --interactive=false --node-rpc-listener 127.0.0.1:26657 --web-listener 127.0.0.1:8888 --no-replay --empty-blocks=false --home "$STOOL_DEMO_KEY_DIR" >"$WORK/node.log" 2>&1 &
NODE=$!
for ((i=0; i<90; i++)); do grep -q 'node is ready' "$WORK/node.log" && break; kill -0 "$NODE" 2>/dev/null || break; sleep 1; done
grep -q 'node is ready' "$WORK/node.log" || { echo 'gnodev failed to start; check GNOROOT and local ports 8888/26657' >&2; exit 1; }
S=("$STOOLCTL" -remote "$RPC" -gnokey "$WORK/gnokey")
swrite() { printf '\n' | "${S[@]}" "$1" -password-stdin "${@:2}"; }
stool() { case $1 in open|book|checkin|close) swrite "$@";; *) "${S[@]}" "$@";; esac; }
integer() {
  local data
  data=$("$GNOKEY" query vm/qeval -data "$REALM.$1" -remote "$RPC")
  [[ $data =~ data:\ \(([0-9]+)\ int64\) ]] || { echo "not an int64: $1" >&2; return 1; }
  echo "${BASH_REMATCH[1]}"
}
advance_to_round() {
  local now
  for ((i=0; i<=WINDOW; i++)); do
    now=$(integer "CurrentRound($WINDOW)")
    if ((now >= $1)); then return; fi
    # Only this local chain: a 1-ugnot transfer makes another block.
    printf '\n' | "$GNOKEY" maketx send -send 1ugnot -to "$GUEST" -gas-fee 1000000ugnot -gas-wanted 300000000 -broadcast -chainid dev -remote "$RPC" -insecure-password-stdin host >/dev/null 2>&1
  done
  echo "height did not reach round $1" >&2; return 1
}
GUEST=$("$GNOKEY" list | awk '$2=="guest" {print $6}')
[[ $GUEST =~ ^g1[a-z0-9]{38}$ ]] || { echo 'cannot read demo guest address' >&2; exit 1; }
stool open -key host -name 'Back room' -seats 3 -deposit 2000000 -window "$WINDOW"
stool book -key guest -id 1
stool book -key late -id 1
round=$(integer 'BookingRound(1)')
[[ $(integer 'BookingRound(2)') == "$round" ]] || { echo 'the two bookings landed in different rounds' >&2; exit 1; }
expect_rejection() {
  local message=$1 out
  shift
  if out=$(stool "$@" 2>&1) || [[ $out != *"$message"* ]]; then
    printf 'Expected "%s", got %s\n' "$message" "$out" >&2
    return 1
  fi
}
expect_rejection 'already booked this round' book -key guest -id 1
expect_rejection 'has not started' checkin -key guest -id 1
check_balance() {
  local out
  out=$(stool escrow -id 1 -round "$round")
  printf '%s\n' "$out"
  grep -Fxq "balance $1 ugnot" <<< "$out"
}
check_balance 4,000,000
advance_to_round "$round"
stool checkin -key guest -id 1
advance_to_round "$((round+1))"
expect_rejection "check-in window is closed" checkin -key late -id 2
expect_rejection "escrow needs" escrow -id 0 -round "$round"
expect_rejection "positive" table -id -1
expect_rejection "unexpected argument" board trailing
stool close -key late -id 1 -round "$round"
check_balance 0
winner=$(stool receipt -id 1)
no_show=$(stool receipt -id 2)
[[ $winner == *'won 4 GNOT'* && $no_show == *'forfeited'* ]]
printf '%s\n\n%s\n' "$winner" "$no_show"
