#!/usr/bin/env bash
# remove-device.sh <device-name>
# Revokes one device immediately and removes it from the persisted config.
set -euo pipefail

WG_DIR=/etc/wireguard
WG_IF=wg0
REGISTRY="$WG_DIR/peers.list"

if [[ $# -ne 1 ]]; then
  echo "usage: sudo remove-device.sh <device-name>" >&2
  exit 1
fi
name=$1

if ! line=$(grep "^$name " "$REGISTRY"); then
  echo "no such device: $name (see: list-devices.sh)" >&2
  exit 1
fi
public_key=$(awk '{print $2}' <<<"$line")

wg set "$WG_IF" peer "$public_key" remove
grep -v "^$name " "$REGISTRY" >"$REGISTRY.tmp"
mv "$REGISTRY.tmp" "$REGISTRY"

{
  cat "$WG_DIR/wg0.conf.base"
  while read -r peer_name peer_pub peer_ip; do
    printf '\n[Peer]\n# %s\nPublicKey = %s\nAllowedIPs = %s/32\n' "$peer_name" "$peer_pub" "$peer_ip"
  done <"$REGISTRY"
} >"$WG_DIR/$WG_IF.conf"
chmod 600 "$WG_DIR/$WG_IF.conf"

echo "device '$name' revoked - its key is useless from now on"
