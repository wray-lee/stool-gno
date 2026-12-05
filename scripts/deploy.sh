#!/usr/bin/env bash
# Deploys the Stool realm to a Gno.land testnet.
#
#   GENESIS_FILE=... KEY=... ./scripts/deploy.sh
#
# The realm uses its owner's address namespace on onyx-1, which needs no
# registration. Onyx and mainnet run the "inert"
# submission policy: the transaction parks the package and an approver enables
# it a few blocks later, so a successful deploy is not a live realm yet.
#
# Never commit a key or a mnemonic. This script reads the key name and a
# password on stdin; it writes nothing to disk.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
GNOKEY="${GNOKEY:-gnokey}"
: "${KEY:?set KEY to a gnokey key name funded on the target chain}"
RPC="${RPC:-https://rpc.onyx.testnets.gno.land:443}"
CHAINID="${CHAINID:-onyx-1}"
PKGPATH="${PKGPATH:-gno.land/r/g15f7sdzduxh5umchk433z275xz8gnw8lqmsa4te/stool}"

echo "deploying $ROOT/r/stool to $PKGPATH on $CHAINID via $RPC"
echo "the package is parked first if the chain runs the inert policy; check vm/qpkgmeta_json after."

"$GNOKEY" maketx addpkg \
  -pkgpath "$PKGPATH" \
  -pkgdir "$ROOT/r/stool" \
  -gas-fee 1000000ugnot -gas-wanted 200000000 \
  -max-deposit 500000000ugnot \
  -broadcast -remote "$RPC" -chainid "$CHAINID" -insecure-password-stdin \
  "$KEY"
