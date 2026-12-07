# oci-wireguard-vpn

Self-hosted, zero-monthly-cost family VPN: WireGuard on an Oracle Cloud
**Always Free** VM, deployed with Terraform and configured with Ansible.
Devices connect with the official WireGuard app by scanning a QR code.

- **Full tunnel**: every client's traffic (IPv4 and IPv6) exits via the server.
- **Per-device keys**: each phone/laptop gets its own keypair; revoking one
  device is one command and never disturbs the others.
- **DNS leak protection**: the server runs its own recursive resolver
  (Unbound); clients only ever use the resolver inside the tunnel.
- **IPv6 leak protection**: client configs route `::/0` into the tunnel while
  the server has no IPv6 egress, so nothing escapes outside the tunnel.
- **Kill switch**: enforced client-side (Android "Always-on VPN + Block
  connections", iOS on-demand). See docs/DEPLOYMENT.md.
- **No logging**: no traffic logs anywhere; Unbound logging off, journald
  volatile, no flow logs, no analytics.
- **Cost**: every resource is Oracle Always Free. See docs/ARCHITECTURE.md
  for the resource-by-resource verification and the watch-list.

## Layout

    terraform/   creates the network + VM on Oracle Cloud (Always Free)
    ansible/     hardens the VM and installs WireGuard + Unbound
    scripts/     server-side device management (add / remove / list + QR)
    tests/       functional test suite (runs in CI on a throwaway runner)
    docs/        architecture & security review, deployment, troubleshooting,
                 recovery, and the failure-mode review

## Quick start (full detail in docs/DEPLOYMENT.md)

1. Create an Oracle Cloud account. **Pick your home region carefully: it is
   permanent and decides the country your VPN appears in.**
2. Create an API key for Terraform and fill `terraform/terraform.tfvars`.
3. `cd terraform && terraform init && terraform apply`
4. `cd ../ansible && ansible-playbook -i inventory.ini playbook.yml`
5. `ssh ubuntu@<server-ip> 'sudo add-device.sh my-phone'` and scan the QR
   code with the WireGuard app.

## Tests and CI

Every push runs terraform validate, ansible-lint, shellcheck, yamllint, a
gitleaks secret scan over the full history, and a functional suite that
deploys the server onto a throwaway runner and tests handshake, traffic,
DNS, firewall, IPv6 blocking, revocation and persistence. See tests/README.md.

docs/SECURITY-REVIEW.md — the final security review with the executed-test
matrix. docs/DEPLOYMENT-CHECKLIST.md — the step-by-step go-live checklist.

## Read first

docs/ARCHITECTURE.md — the honest review: what this protects you from, what
it does not, and the free-tier limits you should know before building.
