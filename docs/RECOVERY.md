# Recovery

## Instance stopped and started (IP changed)

The public IP is ephemeral. After a stop/start, get the new IP from the
Console, update the endpoint on the server
(`echo NEW_IP | sudo tee /etc/wireguard/endpoint`), then update the Endpoint
in each phone's tunnel settings (WireGuard app -> edit tunnel), or re-issue
the device with remove-device.sh + add-device.sh and scan the new QR.
Reboots (not stop/start) keep the IP. The full failure list is in
docs/FAILURE-MODES.md.

## Instance reclaimed or deleted

Nothing on the server is irreplaceable:

1. `cd terraform && terraform apply` (recreates the instance).
2. `cd ../ansible && ansible-playbook -i inventory.ini playbook.yml`.
3. Re-add devices: `sudo add-device.sh <name>` per device and re-scan the QR
   codes. Old keys die with the server; that is a feature, not data loss.

## Lost your SSH key

Without the private key there is no way in (no password auth). Terminate the
instance in the Console and follow the steps above.

## Server compromised

1. Terminate the instance immediately (Console -> Compute -> terminate).
2. Rotate the Oracle API key (Console -> your user -> API keys).
3. Rebuild as above. All device keys are regenerated; re-scan QR codes.

## Backups

Not needed by design: the whole server is reproducible from this repo in
minutes. The only state worth keeping is this repository, terraform.tfvars
and the tfstate file (keep them private; they describe your server).
