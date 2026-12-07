#!/usr/bin/env bash
# run-functional-tests.sh
#
# Functional test suite for the VPN server. Runs the real Ansible playbook
# against THIS machine (a throwaway VM, e.g. a GitHub Actions runner), then
# tests the live result: Ansible idempotency, firewall rules, WireGuard
# handshake and traffic, MTU and fragmentation behaviour, DNS resolution,
# IPv6 leak prevention, file permissions on keys and configs, several
# concurrent clients, persistence across service restarts, device
# revocation, and the rebuild-from-scratch recovery path.
#
# MUST run as root on a disposable Debian/Ubuntu machine with systemd and
# internet access. It changes system state (packages, sysctl, services),
# exactly like a real deployment would. Never run it on a machine you keep.
#
# What this cannot test: the phone app, QR scanning, roaming networks, and
# Oracle's security list at the network edge. Those need the real server;
# see tests/README.md for the executed/not-executed matrix.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
WG_IF=wg0
WG_DIR=/etc/wireguard
TUNNEL_SERVER=10.200.200.1
WG_PORT=51820

PASS=0
FAIL=0
ok()   { PASS=$((PASS+1)); echo "PASS: $*"; }
bad()  { FAIL=$((FAIL+1)); echo "FAIL: $*" >&2; }
check(){ if "$@" >/dev/null 2>&1; then ok "$*"; else bad "$*"; fi; }

NAMESPACES=""
cleanup() {
  for ns in $NAMESPACES; do ip netns del "$ns" 2>/dev/null || true; done
  rm -f /tmp/wgtest-inventory.ini /tmp/wgtest-client*.conf /tmp/wgtest-run2.log
}
trap cleanup EXIT

if [[ $EUID -ne 0 ]]; then
  echo "must run as root on a disposable machine" >&2
  exit 2
fi

# create_client <namespace> <device-name> <mtu>
# Adds a real device with add-device.sh and connects a WireGuard client
# for it inside its own network namespace.
create_client() {
  local ns=$1 name=$2 mtu=$3
  local conf="/tmp/wgtest-client-$name.conf"
  WG_KEEP_CLIENT_CONF="$conf" add-device.sh "$name" >/dev/null
  local priv server_pub ip
  priv=$(awk -F' = ' '/^PrivateKey/{print $2; exit}' "$conf")
  server_pub=$(awk -F' = ' '/^PublicKey/{print $2; exit}' "$conf")
  ip=$(awk -v n="$name" '$1==n {print $3}' "$WG_DIR/peers.list")
  ip netns add "$ns"
  NAMESPACES="$NAMESPACES $ns"
  ip link add "wg-$ns" type wireguard
  wg set "wg-$ns" private-key <(printf '%s' "$priv") listen-port 0 \
    peer "$server_pub" allowed-ips "$TUNNEL_SERVER/32" endpoint "127.0.0.1:$WG_PORT" persistent-keepalive 5
  ip link set "wg-$ns" netns "$ns"
  ip netns exec "$ns" ip addr add "$ip/32" dev "wg-$ns"
  ip netns exec "$ns" ip link set "wg-$ns" mtu "$mtu"
  ip netns exec "$ns" ip link set "wg-$ns" up
  ip netns exec "$ns" ip link set lo up
  # The route needs the interface up first ("Device for nexthop is not up").
  ip netns exec "$ns" ip route add 10.200.200.0/24 dev "wg-$ns"
  sleep 2
}

ns_pings() { ip netns exec "$1" ping -c "${3:-3}" -W 2 "$TUNNEL_SERVER" >/dev/null 2>&1; }

# wait_ping <ns> <seconds>: the server recreates its interface on restart and
# clients re-handshake on their own; measured recovery is up to ~20-25 s, so
# fixed sleeps are not enough. Retry until the timeout.
wait_ping() {
  local ns=$1 limit=$2 start=$SECONDS
  while (( SECONDS - start < limit )); do
    if ip netns exec "$ns" ping -c 1 -W 2 "$TUNNEL_SERVER" >/dev/null 2>&1; then
      return 0
    fi
    sleep 2
  done
  return 1
}

# expect_dead <ns> <seconds>: every ping attempt inside the window must fail.
expect_dead() {
  local ns=$1 limit=$2 start=$SECONDS
  while (( SECONDS - start < limit )); do
    if ip netns exec "$ns" ping -c 1 -W 1 "$TUNNEL_SERVER" >/dev/null 2>&1; then
      return 1
    fi
    sleep 2
  done
  return 0
}

diagnostics() {
  echo "--- server: wg show $WG_IF" >&2
  wg show "$WG_IF" >&2 2>&1 || true
  echo "--- server: ip -br addr" >&2
  ip -br addr >&2 || true
  for ns in $NAMESPACES; do
    echo "--- client $ns: wg show" >&2
    ip netns exec "$ns" wg show 2>&1 >&2 || true
    echo "--- client $ns: routes" >&2
    ip netns exec "$ns" ip route 2>&1 >&2 || true
  done
}

echo "== installing test dependencies (same packages a real server gets) =="
export DEBIAN_FRONTEND=noninteractive
apt-get update -qq
apt-get install -y -qq wireguard-tools unbound qrencode iptables-persistent \
  dnsutils iproute2 iputils-ping python3-pip >/dev/null
command -v ansible-playbook >/dev/null || pip3 install -q ansible-core

echo "== running the real playbook against localhost (first run) =="
printf '[vpn]\nlocalhost ansible_connection=local ansible_python_interpreter=/usr/bin/python3\n\n[vpn:vars]\nwg_port=%s\n' "$WG_PORT" >/tmp/wgtest-inventory.ini
ansible-playbook -i /tmp/wgtest-inventory.ini "$REPO_ROOT/ansible/playbook.yml"

echo
echo "== 1. Ansible idempotency (second run must change nothing) =="
set +e
ansible-playbook -i /tmp/wgtest-inventory.ini "$REPO_ROOT/ansible/playbook.yml" 2>&1 | tee /tmp/wgtest-run2.log | tail -3
run_rc=${PIPESTATUS[0]}
set -e
if [[ $run_rc -eq 0 ]] && grep -Eq 'changed=0\b' /tmp/wgtest-run2.log \
   && ! grep -Eq 'failed=[1-9]' /tmp/wgtest-run2.log; then
  ok "second playbook run is fully idempotent (changed=0, failed=0)"
else
  bad "second run changed or failed something: $(grep -E 'ok=' /tmp/wgtest-run2.log | tail -1)"
fi

echo
echo "== 2. firewall rules =="
check iptables -C INPUT -p udp --dport "$WG_PORT" -j ACCEPT
# Tunnel clients must reach the server's services (the resolver) past the
# Oracle image's REJECT rule.
check iptables -C INPUT -i "$WG_IF" -j ACCEPT
first_reject=$(iptables -L INPUT --line-numbers -n | awk '/REJECT|DROP/{print $1; exit}')
wg_line=$(iptables -L INPUT --line-numbers -n | awk -v p="dpt:$WG_PORT" '$0 ~ p && /ACCEPT/{print $1; exit}')
if [[ -n $wg_line && ( -z $first_reject || $wg_line -lt $first_reject ) ]]; then
  ok "wireguard rule ($wg_line) is above the first REJECT/DROP (${first_reject:-none})"
else
  bad "wireguard rule is not above the REJECT rule"
fi
unexpected=$(ss -lntH | awk '{print $4}' | grep -v '127.0.0'   | grep -v ':22$' | grep -v "^$TUNNEL_SERVER:53$" || true)
if [[ -z $unexpected ]]; then
  ok "external TCP listeners are only sshd and the tunnel resolver"
else
  bad "unexpected TCP listeners: $unexpected"
fi
if ss -lntupH | grep unbound | grep -q "$TUNNEL_SERVER:53" \
   && ! ss -lntupH | grep unbound | grep -vq "$TUNNEL_SERVER"; then
  ok "unbound listens only on $TUNNEL_SERVER"
else
  bad "unbound listening addresses wrong: $(ss -lntupH | grep unbound)"
fi
check iptables -t nat -C POSTROUTING -o "$(ip route | awk '/^default/{print $5; exit}')" -j MASQUERADE
if grep -q "$WG_PORT" /etc/iptables/rules.v4; then
  ok "wireguard rule persisted in rules.v4"
else
  bad "wireguard rule missing from rules.v4"
fi

echo
echo "== 3. WireGuard connectivity (real handshake, real traffic) =="
create_client wgc1 ci-phone-1 1420
if ns_pings wgc1; then ok "client 1 pings the server through the tunnel"; else bad "client 1: no ping"; fi
hs=$(wg show "$WG_IF" latest-handshakes | awk '{print $2}')
if [[ -n $hs && $hs -gt 0 ]]; then ok "handshake completed ($hs)"; else bad "no handshake"; fi

echo
echo "== 4. MTU and fragmentation =="
# WireGuard MTU 1420 -> largest inner ping that must pass with DF set is
# 1420 - 20 (inner IP) - 8 (ICMP) = 1392 bytes of payload.
if ip netns exec wgc1 ping -c 2 -W 2 -M 'do' -s 1392 "$TUNNEL_SERVER" >/dev/null 2>&1; then
  ok "1392-byte DF ping passes at MTU 1420"
else
  bad "1392-byte DF ping failed at MTU 1420"
fi
if ip netns exec wgc1 ping -c 1 -W 2 -M 'do' -s 1393 "$TUNNEL_SERVER" >/dev/null 2>&1; then
  bad "1393-byte DF ping passed at MTU 1420 (PMTUD broken)"
else
  ok "1393-byte DF ping correctly refused at MTU 1420 (PMTUD works)"
fi
# Fragmentation: a 4000-byte ping without DF is fragmented and reassembled.
if ip netns exec wgc1 ping -c 2 -W 2 -s 4000 "$TUNNEL_SERVER" >/dev/null 2>&1; then
  ok "4000-byte ping survives fragmentation and reassembly"
else
  bad "fragmented ping failed"
fi
# Lower client MTU (mobile networks): 1280 -> max DF payload 1252.
ip netns exec wgc1 ip link set wg-wgc1 mtu 1280
if ip netns exec wgc1 ping -c 2 -W 2 -M 'do' -s 1252 "$TUNNEL_SERVER" >/dev/null 2>&1 \
   && ! ip netns exec wgc1 ping -c 1 -W 2 -M 'do' -s 1253 "$TUNNEL_SERVER" >/dev/null 2>&1; then
  ok "client MTU 1280 behaves correctly (1252 passes, 1253 refused)"
else
  bad "client MTU 1280 behaviour wrong"
fi
ip netns exec wgc1 ip link set wg-wgc1 mtu 1420

echo
echo "== 5. DNS resolution and leak prevention =="
answer=$(dig +short +time=3 +tries=2 @"$TUNNEL_SERVER" example.com A 2>/dev/null || true)
if [[ -n $answer ]]; then ok "unbound resolves example.com ($answer)"; else bad "unbound does not resolve"; fi
if grep -q "^DNS = $TUNNEL_SERVER\$" /tmp/wgtest-client-ci-phone-1.conf; then
  ok "client config uses only the tunnel DNS"
else
  bad "client DNS line wrong"
fi

echo
echo "== 6. IPv6 leak prevention =="
if [[ $(sysctl -n net.ipv6.conf.all.disable_ipv6) == 1 ]]; then
  ok "server IPv6 disabled (nothing can egress via IPv6)"
else
  bad "IPv6 still enabled"
fi
if grep -q 'AllowedIPs = 0.0.0.0/0, ::/0' /tmp/wgtest-client-ci-phone-1.conf; then
  ok "client routes ::/0 into the tunnel"
else
  bad "client ::/0 missing"
fi
if [[ -z $(ip -6 route show default 2>/dev/null) ]]; then
  ok "server has no IPv6 default route"
else
  bad "server has an IPv6 default route"
fi

echo
echo "== 7. permissions on generated keys and configs =="
perm_ok=true
expect_perm() { # path mode
  local actual
  actual=$(stat -c '%a %U:%G' "$1" 2>/dev/null || echo "missing")
  if [[ $actual == "$2 root:root" ]]; then
    ok "$1 is $actual"
  else
    bad "$1 is $actual, want $2 root:root"; perm_ok=false
  fi
}
expect_perm "$WG_DIR" 700
expect_perm "$WG_DIR/wg0.conf" 600
expect_perm "$WG_DIR/wg0.conf.base" 600
expect_perm "$WG_DIR/server_private.key" 600
expect_perm "$WG_DIR/peers.list" 600
expect_perm "$WG_DIR/endpoint" 600
expect_perm /tmp/wgtest-client-ci-phone-1.conf 600
expect_perm /usr/local/sbin/add-device.sh 750
expect_perm /usr/local/sbin/remove-device.sh 750
expect_perm /usr/local/sbin/list-devices.sh 750
$perm_ok || echo "permission problems above" >&2

echo
echo "== 8. multiple concurrent clients =="
create_client wgc2 ci-phone-2 1420
create_client wgc3 ci-phone-3 1420
pids=(); rc=0
for ns in wgc1 wgc2 wgc3; do
  ( ns_pings "$ns" 5 || exit 1 ) & pids+=($!)
done
for pid in "${pids[@]}"; do wait "$pid" || rc=1; done
if [[ $rc -eq 0 ]]; then
  ok "3 clients pass traffic concurrently (distinct IPs: $(awk '{print $3}' "$WG_DIR/peers.list" | tr '\n' ' '))"
else
  bad "one of 3 concurrent clients failed"
fi

echo
echo "== 9. persistence across service restarts (reboot equivalent) =="
if [[ $(systemctl is-enabled wg-quick@"$WG_IF") == enabled ]]; then
  ok "wg-quick@$WG_IF enabled at boot"
else
  bad "wg-quick not enabled"
fi
if [[ $(systemctl is-enabled unbound) == enabled ]]; then
  ok "unbound enabled at boot"
else
  bad "unbound not enabled"
fi
systemctl restart wg-quick@"$WG_IF"
systemctl restart unbound
# The server interface is recreated; clients re-handshake on their own
# (measured ~20-25 s). Waiting for that recovery IS the persistence test.
still=0
for ns in wgc1 wgc2 wgc3; do wait_ping "$ns" 60 && still=$((still+1)); done
if [[ $still -eq 3 ]]; then
  ok "all 3 clients recover by themselves after service restarts (peers reloaded from disk)"
else
  bad "only $still/3 clients recover after restart"
  diagnostics
fi

echo
echo "== 10. device revocation (one device, others unaffected) =="
pub2=$(awk '$1=="ci-phone-2" {print $2}' "$WG_DIR/peers.list")
remove-device.sh ci-phone-2 >/dev/null
if ! wg show "$WG_IF" peers | grep -qx "$pub2"; then
  ok "revoked peer removed from the live interface"
else
  bad "revoked peer still on the live interface"
fi
if ! grep -q "$pub2" "$WG_DIR/wg0.conf"; then
  ok "revoked peer removed from the persisted config"
else
  bad "revoked peer still in wg0.conf"
fi
if list-devices.sh | grep -q ci-phone-2; then
  bad "revoked device still listed"
else
  ok "registry no longer lists the revoked device"
fi
if expect_dead wgc2 12; then
  ok "revoked device is locked out"
else
  bad "REVOKED device still has tunnel access"
  diagnostics
fi
if wait_ping wgc1 15 && wait_ping wgc3 15; then
  ok "other devices are unaffected by the revocation"
else
  bad "revocation disturbed other devices"
  diagnostics
fi

echo
echo "== 11. recovery: rebuild-from-scratch path (docs/RECOVERY.md) =="
# Simulate a fresh server on the same machine: no keys, no configs, no peers.
systemctl stop wg-quick@"$WG_IF" unbound
rm -f "$WG_DIR"/server_private.key "$WG_DIR"/server_public.key \
      "$WG_DIR"/wg0.conf "$WG_DIR"/wg0.conf.base "$WG_DIR"/peers.list
ansible-playbook -i /tmp/wgtest-inventory.ini "$REPO_ROOT/ansible/playbook.yml" >/dev/null
create_client wgc4 ci-rebuilt-1 1420
if wait_ping wgc4 30; then
  ok "rebuilt server generates new keys and serves a new device"
else
  bad "rebuild path failed"
  diagnostics
fi
if expect_dead wgc1 10; then
  ok "old keys are dead after rebuild (expected and desirable)"
else
  bad "OLD keys still work after rebuild (should be dead)"
  diagnostics
fi

echo
echo "=============================="
echo "functional tests: $PASS passed, $FAIL failed"
[[ $FAIL -eq 0 ]]
