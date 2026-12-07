#!/usr/bin/env bash
# add-device.sh <device-name>
# Creates a WireGuard keypair and config for one device, activates it live,
# and prints a QR code to scan with the official WireGuard app.
# The device private key is shown once (inside the QR) and never stored.
set -euo pipefail

WG_DIR=/etc/wireguard
WG_IF=wg0
REGISTRY="$WG_DIR/peers.list"
SERVER_TUNNEL_IP=10.200.200.1

if [[ $# -ne 1 ]]; then
  echo "usage: sudo add-device.sh <device-name>" >&2
  exit 1
fi
name=$1
if [[ ! $name =~ ^[a-zA-Z0-9._-]{1,32}$ ]]; then
  echo "invalid name: use letters, digits, dot, dash, underscore (max 32)" >&2
  exit 1
fi
if [[ ! -f $WG_DIR/wg0.conf.base ]]; then
  echo "server not provisioned yet - run the Ansible playbook first" >&2
  exit 1
fi

touch "$REGISTRY"
chmod 600 "$REGISTRY"
if cut -d' ' -f1 "$REGISTRY" | grep -qx "$name"; then
  echo "device '$name' already exists (see: list-devices.sh)" >&2
  exit 1
fi

# Lowest free address in 10.200.200.2-254.
used=$(awk '{print $3}' "$REGISTRY" | cut -d. -f4 | tr '\n' ' ')
next_ip=""
for i in $(seq 2 254); do
  if [[ " $used " != *" $i "* ]]; then
    next_ip="10.200.200.$i"
    break
  fi
done
if [[ -z $next_ip ]]; then
  echo "tunnel subnet is full (253 devices)" >&2
  exit 1
fi

private_key=$(wg genkey)
public_key=$(wg pubkey <<<"$private_key")
server_public_key=$(<"$WG_DIR/server_public.key")
port=$(awk '/^ListenPort/ {print $3}' "$WG_DIR/wg0.conf.base")
endpoint=$(<"$WG_DIR/endpoint")

# Activate live (no restart, other devices unaffected).
wg set "$WG_IF" peer "$public_key" allowed-ips "$next_ip/32"
printf '%s %s %s\n' "$name" "$public_key" "$next_ip" >>"$REGISTRY"

# Persist for reboot: rebuild wg0.conf from base + registry.
{
  cat "$WG_DIR/wg0.conf.base"
  while read -r peer_name peer_pub peer_ip; do
    printf '\n[Peer]\n# %s\nPublicKey = %s\nAllowedIPs = %s/32\n' "$peer_name" "$peer_pub" "$peer_ip"
  done <"$REGISTRY"
} >"$WG_DIR/$WG_IF.conf"
chmod 600 "$WG_DIR/$WG_IF.conf"

client_config=$(cat <<EOF
[Interface]
PrivateKey = $private_key
Address = $next_ip/32
DNS = $SERVER_TUNNEL_IP

[Peer]
PublicKey = $server_public_key
AllowedIPs = 0.0.0.0/0, ::/0
Endpoint = $endpoint:$port
PersistentKeepalive = 25
EOF
)

# Opt-in test/recovery hook: keep a root-owned copy of the client config
# only when explicitly requested. Off by default: the private key is normally
# never stored on the server.
if [[ -n ${WG_KEEP_CLIENT_CONF:-} ]]; then
  umask 077
  printf '%s\n' "$client_config" >"$WG_KEEP_CLIENT_CONF"
fi

qrencode -t ansiutf8 <<<"$client_config"
echo
echo "device '$name' ready at $next_ip - scan the QR code with the WireGuard app"
unset private_key client_config
