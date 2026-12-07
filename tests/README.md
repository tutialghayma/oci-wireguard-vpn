# Tests

## What runs in CI (every push, free GitHub-hosted runners)

- `terraform` job: fmt, init, validate (offline, no Oracle account touched).
- `ansible` job: ansible-lint on the playbook.
- `scripts` job: shellcheck on every shell script.
- `yaml` job: yamllint.
- `secrets` job: gitleaks scans the full Git history for keys and tokens.
- `functional` job: the suite below.

## Functional suite (tests/functional/run-functional-tests.sh)

Deploys the real Ansible playbook onto the throwaway CI runner itself, then
tests the running server:

1. Idempotency: a second playbook run must report changed=0, failed=0.
2. Firewall: WireGuard UDP rule present and above the image's REJECT rule,
   tunnel clients accepted on the wg0 input chain, no unexpected external TCP listeners (only sshd, and the
   resolver on the tunnel IP), Unbound bound only to the tunnel IP, NAT masquerade rule
   present, rules persisted in rules.v4.
3. Connectivity: a real client peer (created by add-device.sh) in a network
   namespace completes a WireGuard handshake and pings through the tunnel.
4. MTU and fragmentation: PMTUD boundaries at MTU 1420 and 1280, plus a
   fragmented 4000-byte ping that must survive reassembly.
5. DNS: Unbound resolves public names; the generated client config points
   DNS only at the tunnel resolver.
6. IPv6 leak prevention: server IPv6 disabled, no IPv6 default route,
   client config routes ::/0 into the tunnel.
7. Permissions: server key, configs, registry, endpoint, client configs and
   scripts verified as root-only (600/700/750).
8. Concurrency: three clients with distinct tunnel IPs pass traffic in
   parallel.
9. Persistence: both services enabled at boot; after restarting them (the
   reboot equivalent), peers reload from the persisted config and all
   clients recover by themselves. Note: a recreated server interface means
   clients re-handshake automatically, measured at ~20-25 s; the suite
   waits for it rather than assuming instant recovery.
10. Revocation: remove-device.sh drops the peer live, from the persisted
    config and the registry; the revoked key passes no traffic; the other
    clients are unaffected.
11. Recovery: the rebuild-from-scratch path (wipe keys and configs, re-run
    the playbook) produces a working server with new keys, and the old keys
    are dead.

## Executed vs. not executed

Everything above runs in CI on every push, against real software on a real
Linux VM. The following cannot be automated without real infrastructure and
are covered by manual checklists instead:

| Not executed in CI | Needs | Covered by |
|---|---|---|
| Oracle security list passing UDP 51820 at the network edge | OCI instance | DEPLOYMENT-CHECKLIST.md "Verify it really works" |
| QR pairing in the phone app, kill-switch toggle | Android device | DEPLOYMENT-CHECKLIST.md "Devices" |
| Frankfurt egress IP / tunnel DNS / no IPv6 leak, live | OCI + Android | DEPLOYMENT-CHECKLIST.md "Verify it really works" |
| Roaming between Wi-Fi and mobile data | Android device | DEPLOYMENT-CHECKLIST.md "Verify it really works" |
| Idle-instance reclamation over weeks | OCI, time | FAILURE-MODES.md |

The full matrix with CI job names is in docs/SECURITY-REVIEW.md.
