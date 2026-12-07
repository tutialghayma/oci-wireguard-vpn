# Deployment readiness checklist

Print this or keep it open while deploying. Every step has a verification.
Nothing here costs money on the un-upgraded Always Free tier.

## Before touching Oracle

- [ ] Repo is at the v1.0.0 release; CI is green on all 6 jobs.
- [ ] You have read docs/ARCHITECTURE.md (honest limitations) and
      docs/FAILURE-MODES.md (recovery paths).
- [ ] Local tools ready: terraform >= 1.5, ansible-core >= 2.16, an SSH
      keypair (`ssh-keygen -t ed25519 -f ~/.ssh/family-vpn`).

## Oracle account (owner only, one time)

- [ ] Oracle account created with YOUR identity and card (verification only,
      no charge; never click "Upgrade to Pay-As-You-Go").
- [ ] Home region confirmed as **eu-frankfurt-1** (permanent; decides the
      country you appear in).
- [ ] API key created (Console -> user -> API keys), private key at
      ~/.oci/oci_api_key.pem with mode 600.
- [ ] terraform.tfvars filled from terraform.tfvars.example and NEVER
      committed; ssh_allowed_cidr set to your current IP/32.

## Deploy

- [ ] `terraform init && terraform apply` succeeds; note the public IP.
      (Out of capacity? FAILURE-MODES.md row 3.)
- [ ] `ansible-playbook -i inventory.ini playbook.yml` finishes with failed=0.
- [ ] Re-run the playbook once: changed=0 (idempotent), failed=0.

## Devices

- [ ] Per phone: `ssh -i ~/.ssh/family-vpn ubuntu@IP 'sudo add-device.sh NAME'`,
      scan the QR in the official WireGuard app.
- [ ] Kill switch per phone: Android Settings -> VPN -> WireGuard ->
      Always-on VPN + Block connections without VPN.
- [ ] `list-devices.sh` shows exactly the devices you added.

## Verify it really works (needs the real server + a phone)

- [ ] With VPN on, ipleak.net shows a Frankfurt IP owned by Oracle.
- [ ] DNS shows only 10.200.200.1 (the tunnel resolver), not your ISP.
- [ ] No IPv6 address leaks.
- [ ] Toggle Wi-Fi off/on (mobile data): the tunnel recovers by itself.
- [ ] Revoke a test device: it loses access immediately; others unaffected.

## After deployment

- [ ] Save somewhere safe: this repo, terraform.tfvars, the tfstate file,
      the SSH private key. Losing the SSH key means rebuild (RECOVERY.md).
- [ ] Do not stop the instance casually (stop/start changes the IP).
- [ ] Optional: budget alert in Oracle (free) as a tripwire, though an
      un-upgraded tier cannot be charged at all.
