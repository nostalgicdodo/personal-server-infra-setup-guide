# Server design

Running record of the design interview. Terms are defined in [GLOSSARY.md](../GLOSSARY.md). Decisions that are hard to reverse have records in [adr/](adr/).

Status: in progress. Nothing has been installed on the server yet.

## Facts the design rests on

- Server: Hostinger KVM 8, with 8 vCPU (virtual CPUs), 32 GB RAM, 400 GB disk and 32 TB monthly transfer. Source: [VPSBenchmarks](https://www.vpsbenchmarks.com/hosters/hostinger/plans/kvm-8).
- Hostinger turns off nested virtualization. Source: [Hostinger support](https://www.hostinger.com/support/?p=431).
- The desktop client is macOS 12 Monterey. The current Tailscale Mac app needs macOS 13 or later. Source: [Tailscale docs](https://tailscale.com/docs/install/mac.md).
- OpenCode runs as a password-protected server (`opencode serve`, `OPENCODE_PASSWORD`) that listens only on localhost by default. Source: [OpenCode docs](https://opencode.ai/docs/cli/web).

## Settled

1. **Bucket granularity is not fixed.** Any purpose can get a Bucket: a client, a single site, a personal project or an agent workload. Buckets can be stopped to free CPU and RAM while keeping their data.
2. **Isolation uses Incus unprivileged system containers.** See [ADR 0001](adr/0001-incus-system-containers-as-buckets.md).
3. **Reset rules.** Deleting a Bucket leaves nothing behind. The Host keeps only the Host Baseline, which one script installs and one removes. A Factory Reset is the provider's OS reinstall.
4. **Access for Claude.** adios created a limited user with its own key. Claude sets up the minimum needed: the Host Baseline and the Control Bucket running OpenCode. adios then drives further work from the agent on the server. Claude documents how to revoke its access afterwards.
5. **Repository.** This repo holds the scripts, glossary and decision records.

## Open

- Host OS: keep Ubuntu 26.04 LTS or switch to NixOS.
- How shared-service Buckets (for example one reverse proxy for all Buckets) receive and route traffic.
- Hardening, Control Bucket powers, remote access from Monterey, preview sharing, teardown.
