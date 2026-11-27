# Server design

Running record of the design interview. Terms are defined in [GLOSSARY.md](../GLOSSARY.md). Decisions that are hard to reverse have records in [adr/](adr/).

Status: in progress. Nothing has been installed on the server yet.

## Facts the design rests on

- Server: Hostinger KVM 8, with 8 vCPU (virtual CPUs), 32 GB RAM, 400 GB disk and 32 TB monthly transfer. Source: [VPSBenchmarks](https://www.vpsbenchmarks.com/hosters/hostinger/plans/kvm-8).
- Hostinger turns off nested virtualization. Source: [Hostinger support](https://www.hostinger.com/support/?p=431).
- The desktop client is macOS 12 Monterey. The current Tailscale Mac app needs macOS 13 or later. Source: [Tailscale docs](https://tailscale.com/docs/install/mac.md).
- Hostinger's hPanel Reinstall wipes all data and the snapshot, but keeps backups. Hostinger keeps one snapshot at a time for 20 days and makes weekly automatic backups. Hostinger's API can recreate the VPS with a post-install script of up to 48 KB. Sources: [OS change](https://www.hostinger.com/support/4965922-how-to-change-the-operating-system-of-your-vps-at-hostinger/), [backups](https://www.hostinger.com/support/1583232-how-to-back-up-or-restore-a-vps-server/), [post-install scripts](https://www.hostinger.com/support/11080657-using-post-install-scripts-with-hostinger-api/).
- The OpenCode desktop app needs macOS 13 or later (version 2.4.2). Source: [Homebrew](https://formulae.brew.sh/cask/opencode-desktop).
- OpenCode runs as a password-protected server (`opencode serve`, `OPENCODE_PASSWORD`) that listens only on localhost by default. Source: [OpenCode docs](https://opencode.ai/docs/cli/web).

## Settled

1. **Bucket granularity is not fixed.** Any purpose can get a Bucket: a client, a single site, a personal project or an agent workload. Buckets can be stopped to free CPU and RAM while keeping their data.
2. **Isolation uses Incus unprivileged system containers.** See [ADR 0001](adr/0001-incus-system-containers-as-buckets.md).
3. **Reset rules.** Deleting a Bucket leaves nothing behind. The Host keeps only the Host Baseline, which one script installs and one removes. A Factory Reset is the provider's OS reinstall.
4. **Access for Claude.** adios created a limited user with its own key. Claude sets up the minimum needed: the Host Baseline and the Control Bucket running OpenCode. adios then drives further work from the agent on the server. Claude documents how to revoke its access afterwards.
5. **Repository.** This repo holds the scripts, glossary and decision records.
6. **Host OS is NixOS 26.05.** The Host Baseline is declared in `configuration.nix` in this repo. Buckets can still run Ubuntu.
7. **One Edge Bucket receives web traffic.** Incus forwards Host ports 80 and 443 into it, so no proxy runs on the Host. Incus network ACLs block traffic between Buckets by default. Each app Bucket accepts only the Edge Bucket, on its app port.
8. **The Edge Bucket runs Caddy.**
9. **Buckets can be stopped, not archived, for now.** Archiving (`incus export`) comes later, when disk gets tight.
10. **Bootstrap is a script adios runs once.** It runs from the Mac's Terminal over SSH, or from hPanel's Web console. It sets up the Host Baseline and the Control Bucket with OpenCode, and the agent there continues the setup from this repo. No credential reaches Claude.
11. **Storage is one Incus btrfs pool file of about 300 GB.**
12. **Swap.** 8 GB zram (compressed swap in RAM, used first) plus a 32 GB swap file on disk at lower priority. Each Bucket opts in through `limits.memory.swap`.
13. **Host hardening.** SSH accepts keys only, with root login and password login off. The firewall allows only 22, 80 and 443 in. NixOS upgrades nightly and reboots at 04:00 IST (India Standard Time) when the kernel changed. No fail2ban.
14. **The Control Bucket is limited to Buckets.** It holds an Incus client certificate restricted to the Bucket projects, so it can't change the Host. Host changes go through this repo, and adios applies them with `nixos-rebuild`.

## Open

- This cloud environment can't open SSH connections, because only HTTPS on port 443 leaves it. That's why decision 10 has adios run the bootstrap.
- Hardening, Control Bucket powers, remote access from Monterey, preview sharing, teardown.
