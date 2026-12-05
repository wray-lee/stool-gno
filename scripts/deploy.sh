#!/usr/bin/env bash
# Broadcast only with a funded signer that owns the manifest namespace.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
GNOKEY="${GNOKEY:-gnokey}"
: "${KEY:?set KEY to the funded owner key name}"
RPC="${RPC:-https://rpc.onyx.testnets.gno.land:443}"
GAS_FEE="${GAS_FEE:-1000000ugnot}"
GAS_WANTED="${GAS_WANTED:-300000000}"
CHAINID="${CHAINID:-onyx-1}"
REALM=$(sed -n 's/^module = "\([^"]*\)"$/\1/p' "$ROOT/r/stool3/gnomod.toml")
: "${REALM:?missing module in r/stool3/gnomod.toml}"
owner=${REALM#gno.land/r/}; owner=${owner%%/*}
signer=$("$GNOKEY" list | awk -v key="$KEY" '$2==key {print $6}')
[[ $signer == "$owner" ]] || { echo "key must own the namespace $owner" >&2; exit 1; }
echo "Deploying $REALM to $CHAINID. Verify live status with vm/qpkgmeta_json after broadcast."
"$GNOKEY" maketx addpkg -pkgpath "$REALM" -pkgdir "$ROOT/r/stool3" \
  -gas-fee "$GAS_FEE" -gas-wanted "$GAS_WANTED" -max-deposit 500000000ugnot \
  -broadcast -remote "$RPC" -chainid "$CHAINID" -insecure-password-stdin "$KEY"
