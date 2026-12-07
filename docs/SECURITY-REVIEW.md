# Final security review (v1.0.0)

Scope: the Terraform configuration, the Ansible role, the device-management
scripts, and the CI pipeline of this repository. Review basis: the
architecture decisions in ARCHITECTURE.md plus the automated evidence below.

## What was executed, and where

| Test | Where it runs | Status |
|---|---|---|
| terraform fmt / init / validate against the real OCI provider | CI `terraform` job | executed |
| ansible-lint (production profile) | CI `ansible` job | executed |
| shellcheck on every script | CI `scripts` job | executed |
| yamllint | CI `yaml` job | executed |
| gitleaks over the full Git history (checksum-verified binary) | CI `secrets` job | executed |
| Playbook idempotency (second run: changed=0, failed=0) | CI `functional` job | executed |
| Firewall: WG rule above REJECT, only sshd and the tunnel resolver exposed, resolver bound to tunnel IP only, NAT rule, rules persisted | CI `functional` job | executed |
| Real WireGuard handshake + traffic through the tunnel | CI `functional` job | executed |
| MTU/PMTUD at 1420 and 1280, fragmentation and reassembly | CI `functional` job | executed |
| DNS resolution via the tunnel resolver; client DNS pinned to it | CI `functional` job | executed |
| IPv6 leak prevention (server IPv6 disabled, no v6 default route, client ::/0 into tunnel) | CI `functional` job | executed |
| File permissions on server keys, configs, registry, endpoint, client configs, scripts | CI `functional` job | executed |
| 3 concurrent clients, distinct tunnel IPs, parallel traffic | CI `functional` job | executed |
| Persistence across restarts, including automatic client re-handshake (~25 s measured) | CI `functional` job | executed |
| Revocation: live, persisted, registry; other clients unaffected | CI `functional` job | executed |
| Rebuild-from-scratch recovery: new keys, new device works, old keys dead | CI `functional` job | executed |

## What still requires real infrastructure (not executed)

| Test | Needs | How it is covered |
|---|---|---|
| Oracle security list actually passes UDP 51820 at the network edge | real OCI instance | DEPLOYMENT.md step 6 + TROUBLESHOOTING.md handshake section |
| Phone app pairing via QR | Android device | DEPLOYMENT.md step 5 |
| Real egress shows Frankfurt IP, tunnel DNS, no IPv6 | real OCI + Android | DEPLOYMENT.md step 6 (ipleak.net checklist) |
| Roaming between Wi-Fi and mobile data | Android device | WireGuard handles re-keying automatically; spot-check after deploy |
| Idle-instance reclamation behaviour over weeks | real OCI, time | ARCHITECTURE.md limitation 4; FAILURE-MODES.md recovery path |

## CI supply-chain posture

- Every GitHub Action is pinned to a full commit SHA (verified against the
  upstream repositories' tags, not typed from memory): actions/checkout
  11bd7190 (v4.2.2), hashicorp/setup-terraform b9cd54a3 (v3.1.2).
- Workflow permissions are `{}`: no job gets any GITHUB_TOKEN access.
- gitleaks is downloaded from its GitHub release and the tarball's SHA256
  is verified before execution; no third-party action is involved.
- The functional job deploys to the throwaway GitHub-hosted runner only.
  No Oracle credentials exist in CI, and none may be added: deployment is
  run by the owner from his own machine.
- Provider versions are pinned by the committed .terraform.lock.hcl.

## Key handling

- Server private key: generated on the server with umask 077, never leaves
  it, mode 600 verified by the functional suite.
- Device private keys: generated per device, shown once inside the QR code,
  never stored (the WG_KEEP_CLIENT_CONF test hook writes a root-only 600
  file and exists only for the CI suite; it is off by default).
- Revocation is per-key and verified live, on disk, and in the registry.

## Residual risks (accepted, documented)

1. Traffic exits from an Oracle IP tied to the owner's Oracle account. This
   is a location-change and untrusted-Wi-Fi tool, not an anonymity system.
2. Oracle can reclaim an idle Always Free instance; rebuild takes minutes
   and old keys die with the server (verified by the recovery test).
3. The server sees client destinations in plaintext, as any VPN server
   does. The mitigation is that the owner operates the server and nothing
   logs (Unbound logging off, journald volatile, no flow logs).
4. Streaming services may block the datacenter IP range.
5. Ephemeral public IP changes on stop/start; phones then need the new
   Endpoint (FAILURE-MODES.md). Reboots keep the IP.

## Findings fixed during development

- Firewall rule insertion moved to the top of the INPUT chain so it lands
  above the Oracle image's REJECT rule regardless of chain length.
- Peer persistence redesigned: wg0.conf is regenerated from a base file
  plus the device registry, so revoke/add can never corrupt the config.
- Personal identifiers purged from all files and all Git history;
  commits use a GitHub noreply address.

Verdict: ready for deployment against a real Always Free tenancy, following
docs/DEPLOYMENT-CHECKLIST.md.
