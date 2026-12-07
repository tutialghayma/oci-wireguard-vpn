# Troubleshooting

## Handshake never completes (phone shows 0 bytes received)

The two classic Oracle causes, both handled by this repo but check them:

1. Security list: UDP 51820 ingress must exist on the subnet (terraform
   creates it).
2. The Oracle Ubuntu image ships its own iptables REJECT rule. The playbook
   inserts an ACCEPT above it and runs `netfilter-persistent save`. Verify:
   `sudo iptables -L INPUT -n | grep 51820`.

Then debug on the server: `sudo tcpdump -ni any udp port 51820`.
Packets arriving but no handshake -> key mismatch: re-create the device with
`remove-device.sh` + `add-device.sh`. No packets at all -> the security list.

## VPN dead right after a server reboot or restart

Expected and self-healing: the server recreates its WireGuard interface and
clients re-handshake automatically within about 30 seconds. If it lasts
longer than a minute, check the handshake section below.

## Connects but no internet on the phone

The PostUp NAT line in /etc/wireguard/wg0.conf must use the real egress
interface name. Check: `ip route | grep default` (ens3, enp0s6, ...). The
playbook detects it automatically; if the image changed, fix the interface
name in wg0.conf and wg0.conf.base, then `sudo systemctl restart wg-quick@wg0`.

## "Out of host capacity" at terraform apply

Frankfurt A1.Flex is capacity-constrained. Try another availability domain
(`availability_domain_number = 1` or `2`), retry at off-peak hours, or use
the default E2.1.Micro shape.

## Slow speeds

- E2.1.Micro is capped at 50 Mbps total for all devices combined.
- Some mobile networks need a lower MTU: set `MTU = 1280` in the phone's
  tunnel config (WireGuard app -> edit tunnel).

## Everything stopped working overnight

Check whether Oracle reclaimed the instance (Console -> Compute). If gone:
docs/RECOVERY.md.
