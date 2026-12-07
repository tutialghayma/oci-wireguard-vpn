# Failure modes and recovery review

Every failure this deployment can realistically hit, what it looks like, and
the exact way back. Nothing here costs money: the un-upgraded Always Free
tier cannot be charged.

## During deployment

| Failure | Sign | Recovery |
|---|---|---|
| Wrong home region | Always Free compute refused, or VPN appears in the wrong country | Home region is permanent. If it is wrong, the only clean fix is a new tenancy with the right region chosen at signup. Choose carefully. |
| "Out of host capacity" | terraform apply fails on the instance | Try `availability_domain_number = 1` then `2`; retry at off-peak hours (late night UTC); keep the default E2.1.Micro, which is far less contended than A1.Flex. |
| Partial terraform apply | apply stops mid-way | Safe to re-run `terraform apply`: Terraform is declarative and resumes. On the free tier a half-created VCN/VM is not billable. |
| Ansible run fails mid-playbook | red error, some tasks done | Fix the cause and re-run the same command. The playbook is idempotent. Server keys and wg0.conf are created once (`force: false`), so re-runs never wipe devices already added. |
| SSH locked out after applying ssh_allowed_cidr | connection timed out | Your IP changed. Get the new one (ifconfig.me from another network or phone hotspot), update terraform.tfvars, `terraform apply` updates the security list in place. |

## After deployment

| Failure | Sign | Recovery |
|---|---|---|
| Instance stopped and started | VPN dead, old IP unreachable | **The public IP is ephemeral: stop/start changes it.** Get the new IP from the Console, `ssh ubuntu@NEW_IP 'echo NEW_IP | sudo tee /etc/wireguard/endpoint'`, then on each phone edit the tunnel's Endpoint to the new IP (or remove-device + add-device and re-scan the QR). Avoid stopping the instance; reboots keep the IP. |
| Oracle reclaims an "idle" instance | instance gone from the Console | Full rebuild in minutes: terraform apply, ansible-playbook, re-add devices (new QR codes). Old keys die with the server - that is a security feature. Daily use keeps an instance "active"; see ARCHITECTURE.md for the idle thresholds. |
| Unbound stops resolving | tunnel up, no DNS | `ssh ... 'sudo systemctl status unbound'`, restart it. Clients have no fallback resolver by design, so DNS fails closed, never leaking to the ISP. |
| Lost phone | device in the wrong hands | `remove-device.sh <name>` - one command, immediate, other devices untouched. |
| Lost SSH private key | cannot log in at all | There is no password login to fall back on. Terminate the instance and rebuild (terraform + ansible). Keep the key in more than one safe place. |
| Terraform state lost | terraform wants to recreate everything | Either rebuild cleanly (terminate old resources in the Console, apply fresh) or `terraform import` the existing resources. No data is lost either way: the server is reproducible. |
| Suspected compromise | anything unexplained | Terminate the instance immediately, rotate the Oracle API key, rebuild, re-issue every device. See docs/RECOVERY.md. |
| Free account closed for inactivity | cannot log in to Oracle | Oracle can close free tenancies after long inactivity. Logging in once in a while and having a running instance avoids this. If closed: new tenancy, same repo. |

## What "verified in CI" does and does not cover

The functional suite proves the server-side software end to end on a real
Linux VM: handshake, traffic, DNS, firewall, IPv6 blocking, revocation,
persistence. It cannot exercise Oracle's network edge (security list), the
phone app, or QR scanning. Step 6 of docs/DEPLOYMENT.md is the live
checklist for those.
