#!/usr/bin/env bash
# Offline check: the pinned gnokey must parse the command rendered by the realm.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
GNOKEY="${GNOKEY:-gnokey}"
GNOKEY=$(command -v "$GNOKEY")
version=$(go version -m "$GNOKEY")
[[ $version == *$'mod\tgithub.com/gnolang/gno\tv1.8.1\t'* ]] || { echo "need gnokey built from gno v1.8.1" >&2; exit 1; }
WORK=$(mktemp -d /tmp/stool-native-command.XXXXXX)
trap 'rm -rf "$WORK"' EXIT
cd "$ROOT/r/stool3"
gno test -run TestNativeBookingCommandWithGnokey -v . > "$WORK/test.log" 2>&1
command=$(sed -n '/gnokey maketx call/,/```/p' "$WORK/test.log" | sed '$d')
[[ -n $command ]] || { echo "no rendered command in gno test output" >&2; exit 1; }
command=$(printf '%s' "$command" | tr -d '\\' | sed 's/ -broadcast / -broadcast=false /')
argv=()
while IFS= read -r line; do
	line=$(printf '%s' "$line" | sed -e 's/\${GAS_FEE:-1000000ugnot}/1000000ugnot/g' -e 's/\${GAS_WANTED:-300000000}/300000000/g' -e 's/\${KEY:?}/g1q85yhlphu3u04c9yurg6np6h3567wkxrcra5nt/g' -e 's|\${RPC:?}|http://127.0.0.1:26657|g' -e 's/\${CHAIN_ID:?}/dev/g')
	eval "words=($line)"
	argv+=("${words[@]}")
done <<< "$command"
out=$("$GNOKEY" "${argv[@]:1}")
grep -Fq '"args":["1",' <<< "$out"
printf '%s\n' "$out"
