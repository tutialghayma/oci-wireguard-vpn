# Architecture, security and limitations review

Read this before deploying. It says what this VPN does, what it protects
against, what it deliberately does not do, and proves that every resource is
Oracle Always Free with no hidden charges.

## Architecture

```
Android phones (official WireGuard app)
        |  WireGuard tunnel (UDP 51820, ChaCha20/Poly1305, Curve25519)
        v
Oracle Cloud Always Free VM (Ubuntu 24.04, eu-frankfurt-1)
  - wg0 interface 10.200.200.1/24, one peer per device, own keypair each
  - Unbound: recursive DNS resolver listening only on the tunnel IP
  - iptables: NAT to the internet, no other inbound ports
        v
     Internet (sites see a German Oracle IP)
```

- **Terraform** (`terraform/`) creates only: VCN, internet gateway, route
  table, security list, subnet, and one compute instance with an ephemeral
  public IP. Nothing else.
- **Ansible** (`ansible/`) hardens the VM and installs WireGuard + Unbound.
- **Scripts** (`scripts/`, installed to `/usr/local/sbin` on the server) add,
  revoke and list devices. One keypair per device; revoking a device is one
  command and never touches the others.

## Security decisions and why

| Decision | Reason |
|---|---|
| One keypair per device | Revocation is per-device; a lost phone costs one command. |
| Device private keys never stored on the server | Shown once inside the QR code at creation, then discarded. |
| `AllowedIPs = 0.0.0.0/0, ::/0` on clients | Full tunnel: nothing bypasses the VPN, including IPv6. |
| Server IPv6 disabled | The server has no IPv6 egress, so IPv6 packets can only be dropped inside the tunnel, never leaked around it. |
| Unbound resolver on the tunnel IP | Clients never touch the ISP's or Google's DNS; no DNS leaks. |
| SSH restricted (`ssh_allowed_cidr`) | Only your IP can even attempt SSH; key-only auth (Ubuntu default, no passwords). |
| Security list: only TCP/22 (your IP) + UDP/51820 (world) + ICMP MTU | WireGuard must be reachable from roaming phones; everything else is closed. |
| No logging | Unbound `logfile: ""`, journald volatile, no flow logs, WireGuard logs nothing about traffic. |
| Unattended security upgrades | The server patches itself. |
| Kill switch is client-side | A server cannot kill a client's traffic. Android: Settings -> Network -> VPN -> WireGuard -> "Always-on VPN" + "Block connections without VPN". |

## Honest limitations

1. **This is not an anonymity tool.** Traffic exits from an Oracle IP tied to
   your Oracle account. It changes your visible country and protects you on
   untrusted Wi-Fi; it does not make you anonymous to Oracle or to anyone who
   can connect the account to you.
2. **Datacenter IP.** Netflix and similar services often block Oracle IP
   ranges. Location change works for ordinary sites and apps; streaming
   geo-unblocking is not guaranteed and is not a goal of this setup.
3. **Speed.** The reliable free shape (E2.1.Micro, AMD) caps at 50 Mbps total.
   The Arm A1.Flex shape is faster but Frankfurt frequently reports "out of
   host capacity" for it; retry at off-peak hours, another availability
   domain, or accept the Micro.
4. **Reclamation.** Oracle may reclaim an Always Free instance it considers
   idle (7 days under ~20% CPU/network/memory). Daily use keeps it active;
   docs/RECOVERY.md covers rebuild if it happens anyway.
5. **No redundancy.** One server, one region. If Frankfurt is down, the VPN
   is down. That is the price of free.
6. **Ephemeral public IP.** Stop/start of the instance changes the server
   IP and every phone's Endpoint must be updated (docs/FAILURE-MODES.md).
   Reboots keep the IP. (A reserved IP would fix this but is the one Oracle
   resource that can bill when unattached, so this project does not use one.)
7. **IPv6 inside the tunnel is dead by design.** Sites that are IPv6-only
   (rare) will not load while connected. This is the simple, leak-proof
   choice.

## Cost verification: every resource is Always Free

| Resource in terraform/ | Always Free status |
|---|---|
| VM.Standard.E2.1.Micro (default) | Always Free: up to 2 per tenancy |
| VM.Standard.A1.Flex (optional, 1 OCPU / 6 GB) | Always Free allowance: 2 OCPUs + 12 GB total; we stay under |
| Boot volume 47 GB (default) | Always Free: 200 GB block storage total |
| VCN, subnet, route table, internet gateway, security list | Always Free (networking has no charge at this scale) |
| Ephemeral public IP | Free with the instance; no reserved IP is created |
| Outbound traffic | 10 TB/month free; one family is orders of magnitude below |
| Terraform / Ansible / WireGuard / Unbound | Open source, no license cost |

**The strongest cost protection: stay on the Free Tier and never click
"Upgrade to Pay-As-You-Go".** On an un-upgraded account, Oracle cannot charge
the card: anything outside the Always Free allowance simply cannot be
created. The card is used for identity verification only. If you ever do
upgrade, Always Free resources stay free, but mistakes become billable, so
this project is designed to run entirely on the un-upgraded tier.

Optional extra safety: set a compartment quota of zero on paid shapes, and a
budget alert (Budgets are free) on the tenancy.

## What only you can do

1. Create the Oracle account (identity + card verification) and pick
   **eu-frankfurt-1 as the home region** — it is permanent.
2. Create the Terraform API key (Console -> your user -> API keys).
3. Run `terraform apply` and `ansible-playbook` (or hand credentials through
   a vault link — never paste keys in chat).
4. Create the private GitHub repo if you want this code hosted (private:
   it describes your server).
5. Scan QR codes on the phones and enable the Android kill switch.
