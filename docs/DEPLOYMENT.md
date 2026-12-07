# Deployment

## 0. Before you start

- An Oracle Cloud account. **Choose home region `eu-frankfurt-1` at signup:
  it is permanent and is what makes you appear in Germany.** Always Free
  compute exists only in the home region.
- A computer with Terraform >= 1.5 and Ansible >= 2.16 (`pip install ansible-core`).
- Never click "Upgrade to Pay-As-You-Go"; the un-upgraded tier cannot be charged.

## 1. Terraform API credentials

Oracle Console -> identity (top right) -> your user -> API keys -> Add API key
-> generate pair. Download the private key to `~/.oci/oci_api_key.pem` and
note tenancy OCID, user OCID, fingerprint.

## 2. SSH key

    ssh-keygen -t ed25519 -f ~/.ssh/family-vpn

## 3. Configure and apply

    cd terraform
    cp terraform.tfvars.example terraform.tfvars   # fill it in
    # set ssh_allowed_cidr to YOUR.IP/32 (see https://ifconfig.me)
    terraform init
    terraform apply

"Out of host capacity": for A1.Flex in Frankfurt this is common; try
`availability_domain_number = 1` then `2`, retry off-peak, or keep the
default Micro shape.

The apply prints the server IP and writes `ansible/inventory.ini`.

## 4. Configure the server

    cd ../ansible
    ansible-playbook -i inventory.ini playbook.yml

## 5. Add phones (Android)

    ssh -i ~/.ssh/family-vpn ubuntu@<server-ip> 'sudo add-device.sh my-phone'

Scan the QR code in the official WireGuard app. Then the kill switch:
system Settings -> Network & internet -> VPN -> WireGuard (gear icon) ->
enable **Always-on VPN** and **Block connections without VPN**.

Revoke any device, any time, without touching the others:

    ssh -i ~/.ssh/family-vpn ubuntu@<server-ip> 'sudo remove-device.sh my-phone'

**If anything fails, docs/FAILURE-MODES.md lists every known failure and its
recovery.** Two worth knowing before you start: the public IP is ephemeral
(stop/start changes it; reboots keep it), and "out of host capacity" in
Frankfurt is normal for the Arm shape - the default Micro shape avoids it.

## 6. Verify

On a connected phone: ipleak.net should show a Frankfurt IP (Oracle), the
tunnel DNS (10.200.200.1), and no IPv6. Disable the VPN and compare.
