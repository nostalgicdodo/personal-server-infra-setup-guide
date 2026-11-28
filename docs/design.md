# Server design

The design every server built from this template follows. Terms are defined in [GLOSSARY.md](../GLOSSARY.md). Decisions that are hard to reverse have records in [__this-project/decisions/](../__this-project/decisions/). Facts about a specific hosting plan live in its [Host Adapter](../adapters/).

Status: signed off by the Owner on 2026-11-27. Work is tracked in spec issues #2 and #13.

## Facts the design rests on

- Budget VPS (Virtual Private Server) plans often turn off nested virtualization, so the design must not need it. See the Host Adapter for each plan.
- OpenCode runs as a password-protected server (`opencode serve`, `OPENCODE_SERVER_PASSWORD`) that listens only on localhost by default. Source: [OpenCode docs](https://opencode.ai/docs/cli/web).
- The OpenCode desktop app (Electron-based since 2026) needs macOS 13 or later. Sources: [Homebrew](https://formulae.brew.sh/cask/opencode-desktop), [OpenCode blog](https://dev.to/brendonovich/moving-opencode-desktop-to-electron-4hip).
- The current Tailscale Mac app needs macOS 13 or later. Source: [Tailscale docs](https://tailscale.com/docs/install/mac.md).
- Since February 2026, Anthropic has allowed Claude subscription sign-in only in Claude Code and claude.ai. OpenCode 2.2.3 (30 October 2026) added a "Claude Agent" provider that goes through an installed, signed-in Claude Code CLI, so Pro and Max plans work again. Usage limits still apply. Sources (secondary): [AlternativeTo](https://alternativeto.net/news/2026/2/anthropic-officially-bans-using-subscription-authentication-for-third-party-claude-use), [dealroom](https://dealroom.co/news/168710-opencode-brings-claude-subscriptions-back-ten-months-after-anthropic-shu/), [dayverse](https://dayverse.id/en/articles/opencode-reintroduces-claude-subscription-support/).
- Checked on 28 November 2026: the npm registry's newest OpenCode is 1.19.6 (17 November 2026). It has no 2.x release, and its binary has no Claude Agent provider, so the claim above looks wrong. The Control Room installs 1.19.6, and decision 17 waits on the Owner.
- Electron plans to drop macOS 12 in line with Chromium M151. The 13.0 deployment target landed in the Electron 44 line. Sources: [Electron PR #49697](https://releases.electronjs.org/pr/49697), [PR #52286](https://releases.electronjs.org/pr/52286).
- macOS code signing for Electron apps works only on macOS. Source: [electron-builder](https://www.electron.build/docs/features/multi-platform-build).
- DNS (Domain Name System) wildcards are allowed only as the leftmost label, and a wildcard TLS (Transport Layer Security) certificate covers exactly one label. Source: RFC 4592. Hostnames allow only letters, digits and hyphens (RFC 1123), and public certificate authorities refuse names with underscores. Labels with hyphens in the third and fourth positions are reserved (RFC 5891).

## Settled

1. **Server Room granularity is not fixed.** Any purpose can get a Server Room: a client, a single site, a personal project or an agent workload. Server Rooms can be stopped to free CPU and RAM while keeping their data.
2. **Isolation uses Incus unprivileged system containers.** See [ADR 0001](../__this-project/decisions/0001-incus-system-containers-as-server-rooms.md).
3. **Reset rules.** Deleting a Server Room leaves nothing behind. The Host keeps only the Host Baseline, which is declared in one place and removed as one unit. A Factory Reset is the hosting provider's OS reinstall.
4. **Agents start from this repo.** An agent setting up a new server reads `AGENTS.md`, picks the matching Host Adapter (or writes a new one), and asks the Owner for anything else it needs: specs, domain, time zone and client OS. Values specific to one server stay on that server in an untracked file and never get committed.
5. **Host OS is NixOS.** The Host Baseline is declared in `host/baseline.nix` in this repo, with per-server values in an untracked `server.nix`. Server Rooms can still run Ubuntu.
6. **One Edge Room receives web traffic.** Incus forwards Host ports 80 and 443 into it, so no proxy runs on the Host. Incus network ACLs (access control lists) block traffic between Server Rooms by default. Each app Server Room accepts only the Edge Room, on its app port.
7. **The Edge Room runs Caddy.**
8. **Server Rooms can be stopped, not archived, for now.** Archiving (`incus export`) comes later, when disk gets tight.
9. **The Owner runs the bootstrap once.** The Owner runs a script over SSH or from the provider's web console. It sets up the Host Baseline and the Control Room, and the agent there carries on from this repo. No credential ever reaches an outside agent.
10. **Storage is one Incus btrfs pool file** of about 75% of the disk.
11. **Swap.** zram of 25% of RAM (compressed swap in RAM, used first), plus a disk swap file equal to RAM at lower priority. Every Server Room may use swap: the restricted `rooms` project forbids `limits.memory.swap`, so a per-room switch is not possible (open question for the Owner).
12. **Host hardening.** SSH accepts keys only, with root login and password login off. The firewall allows only 22, 80 and 443 in from outside; the internal Incus bridge also gets DNS (Domain Name System), DHCP (Dynamic Host Configuration Protocol) and the Incus API on 8443. NixOS upgrades nightly, and reboots at 04:00 Owner time when the kernel changed. No fail2ban.
13. **The Control Room is limited to Server Rooms.** It holds an Incus client certificate restricted to the Server Room projects, so it can't change the Host. Host changes go through this repo, and the Owner applies them with `nixos-rebuild`.
14. **The Scratchpad Room is separate from the Control Room.** It has no powers over other Server Rooms.
15. **GitHub access uses a deploy key** generated inside the Control Room and scoped to this repo.
16. **Agents use Claude from Anthropic.**
17. **The Control Room runs OpenCode on a Claude subscription.** OpenCode's "Claude Agent" provider (OpenCode 2.2.3 or later) drives a signed-in Claude Code CLI, so Claude Code is installed there too and works as a fallback.
18. **The Owner may build a custom OpenCode desktop app for an unsupported desktop OS.** The build runs in the Scratchpad Room. It pins the newest Electron that still supports that OS, and the Owner finishes signing and installing it on the desktop.
19. **Preview addresses are `<name>--<project>.previews.<domain>`.** `<name>` is a label or a commit hash. One wildcard DNS record pair covers all of them: `*.previews` A and AAAA. Caddy issues a certificate per name when a Preview is added, and every Preview has a password by default.
20. **File transfer uses SFTP (SSH File Transfer Protocol)** through an SSH port forward to the target Server Room. No Server Room's SSH port is exposed publicly.
21. **Staging Site addresses are `<name>--<project>.stagings.<domain>`.** The wildcard pair is `*.stagings` A and AAAA. A client's own subdomain, pointed at the server with a CNAME record, is used when the client asks.
22. **Backups are chosen per Server Room.** When creating a Server Room, the agent always asks the Owner for its backup policy. The default it offers is a snapshot before any agent change, nightly snapshots kept 7 days, and the provider's whole-server backup.
23. **Teardown.** Deleting a Server Room is one documented operation that also removes its Caddy routes and firewall rules. Removing everything is a Factory Reset.
24. **Auto-Sleep is the default** for every Server Room except the Control, Scratchpad and Edge Rooms.
25. **Auto-Sleep uses stock Sablier with its systemd provider.** Sablier has no Incus provider as of v1.21 (November 2026). Sablier runs in the Control Room. Each sleeping Server Room gets a systemd unit there that wraps `incus start` and `incus stop`, stays "activating" until the app passes its health check, and exits if the Server Room stops by other means. The Edge Room's Caddy, through Sablier's Caddy module, may reach only Sablier's port. Password checks run before Sablier, so unauthenticated requests never wake a Server Room. See [ADR 0002](../__this-project/decisions/0002-sablier-systemd-bridge-for-auto-sleep.md).
26. **Auto-Sleep defaults.** A Server Room sleeps after 41 minutes without requests. Browsers get a "starting" page, and API or webhook Server Rooms wait for the app instead. Each Server Room can override both.
27. **Scheduled work never lives in a sleeping Server Room.** An app with background or scheduled jobs is split: only the public-facing part gets Auto-Sleep, and the job runner is a separate always-on Server Room.
28. **Address labels.** `<name>` is at least 3 characters (letters, digits, hyphens), `<project>` uses only letters and digits, and the whole `<name>--<project>` label is at most 63 characters.
29. **Shared Service Rooms sleep when all their consumers sleep.** Consumer units declare `Requires=` on the shared unit, which is marked `StopWhenUnneeded=yes`. Waking a consumer wakes its Shared Service Rooms first, and systemd stops a Shared Service Room once no consumer unit is running. This is part of the first implementation.
30. **No Sablier fork.** A native Incus provider is an optional upstream contribution for later.

## Open

- None. The design is signed off.
