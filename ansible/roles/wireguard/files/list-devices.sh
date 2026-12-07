#!/usr/bin/env bash
# list-devices.sh - registered devices and their live connection state.
set -euo pipefail

WG_DIR=/etc/wireguard
REGISTRY="$WG_DIR/peers.list"

echo "registered devices (name, tunnel IP):"
if [[ -s $REGISTRY ]]; then
  awk '{printf "  %-24s %s\n", $1, $3}' "$REGISTRY"
else
  echo "  (none yet - add one with add-device.sh)"
fi

echo
echo "live state:"
wg show wg0 | awk '
  /^peer:/ {peer=$2}
  /latest handshake:/ {hs=$3 " " $4 " " $5}
  /transfer:/ {print "  " substr(peer,1,12) "... handshake " hs " ago, transfer " $2 " " $3}
'
