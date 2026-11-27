# Server design

The design every server built from this template follows. Terms are defined in [GLOSSARY.md](../GLOSSARY.md). Decisions that are hard to reverse have records in [adr/](adr/). Facts about a specific hosting plan live in its [Host Adapter](../adapters/).

Status: in progress. The design interview is still running.

## Facts the design rests on

- Budget VPS (Virtual Private Server) plans often turn off nested virtualization, so the design must not need it. See the Host Adapter for each plan.
- OpenCode runs as a password-protected server (`opencode serve`, `OPENCODE_PASSWORD`) that listens only on localhost by default. Source: [OpenCode docs](https://opencode.ai/docs/cli/web).
- The OpenCode desktop app (Electron-based since 2026) needs macOS 13 or later. Sources: [Homebrew](https://formulae.brew.sh/cask/opencode-desktop), [OpenCode blog](https://dev.to/brendonovich/moving-opencode-desktop-to-electron-4hip).
- The current Tailscale Mac app needs macOS 13 or later. Source: [Tailscale docs](https://tailscale.com/docs/install/mac.md).
- Anthropic allows Claude Pro and Max subscriptions only in Claude Code and claude.ai. Other tools such as OpenCode need an Anthropic API key. Sources: [AlternativeTo](https://alternativeto.net/news/2026/2/anthropic-officially-bans-using-subscription-authentication-for-third-party-claude-use), [OpenCode error notes](https://www.developersdigest.tech/errors/opencode/claude-code-credential-only).
- DNS (Domain Name System) wildcards are allowed only as the leftmost label, and a wildcard TLS (Transport Layer Security) certificate covers exactly one label. Source: RFC 4592.

## Settled

1. **Bucket granularity is not fixed.** Any purpose can get a Bucket: a client, a single site, a personal project or an agent workload. Buckets can be stopped to free CPU and RAM while keeping their data.
2. **Isolation uses Incus unprivileged system containers.** See [ADR 0001](adr/0001-incus-system-containers-as-buckets.md).
3. **Reset rules.** Deleting a Bucket leaves nothing behind. The Host keeps only the Host Baseline, which is declared in one place and removed as one unit. A Factory Reset is the hosting provider's OS reinstall.
4. **Agents start from this repo.** An agent setting up a new server reads `AGENTS.md`, picks the matching Host Adapter (or writes a new one), and asks the Owner for anything else it needs: specs, domain, time zone and client OS. Values specific to one server stay on that server in an untracked file and never get committed.
5. **Host OS is NixOS.** The Host Baseline is declared in `configuration.nix` in this repo. Buckets can still run Ubuntu.
6. **One Edge Bucket receives web traffic.** Incus forwards Host ports 80 and 443 into it, so no proxy runs on the Host. Incus network ACLs (access control lists) block traffic between Buckets by default. Each app Bucket accepts only the Edge Bucket, on its app port.
7. **The Edge Bucket runs Caddy.**
8. **Buckets can be stopped, not archived, for now.** Archiving (`incus export`) comes later, when disk gets tight.
9. **The Owner runs the bootstrap once.** The Owner runs a script over SSH or from the provider's web console. It sets up the Host Baseline and the Control Bucket, and the agent there carries on from this repo. No credential ever reaches an outside agent.
10. **Storage is one Incus btrfs pool file** of about 75% of the disk.
11. **Swap.** zram of 25% of RAM (compressed swap in RAM, used first), plus a disk swap file equal to RAM at lower priority. Each Bucket opts in through `limits.memory.swap`.
12. **Host hardening.** SSH accepts keys only, with root login and password login off. The firewall allows only 22, 80 and 443 in. NixOS upgrades nightly, and reboots at 04:00 Owner time when the kernel changed. No fail2ban.
13. **The Control Bucket is limited to Buckets.** It holds an Incus client certificate restricted to the Bucket projects, so it can't change the Host. Host changes go through this repo, and the Owner applies them with `nixos-rebuild`.
14. **The Scratchpad Bucket is separate from the Control Bucket.** It has no powers over other Buckets.
15. **GitHub access uses a deploy key** generated inside the Control Bucket and scoped to this repo.
16. **Agents use Claude from Anthropic.**

## Open

- Agent tool: OpenCode with an API key, or Claude Code with a subscription driven from claude.ai.
- Preview addresses and their TLS certificates.
- Remote access, client staging domains, teardown.
