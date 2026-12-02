# Server design

The design every server built from this template follows. Terms are defined in [GLOSSARY.md](../GLOSSARY.md). Decisions that are hard to reverse have records in [__this-project/decisions/](../__this-project/decisions/). Facts about a specific hosting plan live in its [Host Adapter](../adapters/).

Status: signed off by the Owner on 2026-11-27. Work is tracked in spec issues #2 and #13. Items 31 to 40 (Scratch Spaces and the rename) were added on 2026-11-30.

## Facts the design rests on

- Budget VPS (Virtual Private Server) plans often turn off nested virtualization, so the design must not need it. See the Host Adapter for each plan.
- OpenCode runs as a password-protected server (`opencode serve`, `OPENCODE_SERVER_PASSWORD`) that listens only on localhost by default. Source: [OpenCode docs](https://opencode.ai/docs/cli/web).
- The OpenCode desktop app (Electron-based since 2026) needs macOS 13 or later. Sources: [Homebrew](https://formulae.brew.sh/cask/opencode-desktop), [OpenCode blog](https://dev.to/brendonovich/moving-opencode-desktop-to-electron-4hip).
- The current Tailscale Mac app needs macOS 13 or later. Source: [Tailscale docs](https://tailscale.com/docs/install/mac.md).
- Since February 2026, Anthropic has allowed Claude subscription sign-in only in Claude Code and claude.ai. OpenCode 2.2.3 (30 October 2026) added a "Claude Agent" provider that goes through an installed, signed-in Claude Code CLI, so Pro and Max plans work again. Usage limits still apply. Sources (secondary): [AlternativeTo](https://alternativeto.net/news/2026/2/anthropic-officially-bans-using-subscription-authentication-for-third-party-claude-use), [dealroom](https://dealroom.co/news/168710-opencode-brings-claude-subscriptions-back-ten-months-after-anthropic-shu/), [dayverse](https://dayverse.id/en/articles/opencode-reintroduces-claude-subscription-support/).
- Electron plans to drop macOS 12 in line with Chromium M151. The 13.0 deployment target landed in the Electron 44 line. Sources: [Electron PR #49697](https://releases.electronjs.org/pr/49697), [PR #52286](https://releases.electronjs.org/pr/52286).
- macOS code signing for Electron apps works only on macOS. Source: [electron-builder](https://www.electron.build/docs/features/multi-platform-build).
- DNS (Domain Name System) wildcards are allowed only as the leftmost label, and a wildcard TLS (Transport Layer Security) certificate covers exactly one label. Source: RFC 4592. Hostnames allow only letters, digits and hyphens (RFC 1123), and public certificate authorities refuse names with underscores. Labels with hyphens in the third and fourth positions are reserved (RFC 5891).

## Settled

1. **Virtual Space granularity is not fixed.** Any purpose can get a Virtual Space: a client, a single site, a personal project or an agent workload. Virtual Spaces can be stopped to free CPU and RAM while keeping their data.
2. **Isolation uses Incus unprivileged system containers.** See [ADR 0001](../__this-project/decisions/0001-incus-system-containers-as-virtual-spaces.md).
3. **Reset rules.** Deleting a Virtual Space leaves nothing behind. The Host keeps only the Host Baseline, which is declared in one place and removed as one unit. A Factory Reset is the hosting provider's OS reinstall.
4. **Agents start from this repo.** An agent setting up a new server reads `AGENTS.md`, picks the matching Host Adapter (or writes a new one), and asks the Owner for anything else it needs: specs, domain, time zone and client OS. Values specific to one server stay on that server in an untracked file and never get committed.
5. **Host OS is NixOS.** The Host Baseline is declared in `host/baseline.nix` in this repo, with per-server values in an untracked `server.nix`. Virtual Spaces can still run Ubuntu.
6. **One Edge Space receives web traffic.** Incus forwards Host ports 80 and 443 into it, so no proxy runs on the Host. Incus network ACLs (access control lists) block traffic between Virtual Spaces by default. Each app Virtual Space accepts only the Edge Space, on its app port.
7. **The Edge Space runs Caddy.**
8. **Virtual Spaces can be stopped, not archived, for now.** Archiving (`incus export`) comes later, when disk gets tight.
9. **The Owner runs the bootstrap once.** The Owner runs a script over SSH or from the provider's web console. It sets up the Host Baseline and the Control Space, and the agent there carries on from this repo. No credential ever reaches an outside agent.
10. **Storage is one Incus btrfs pool file** of about 75% of the disk.
11. **Swap.** zram of 25% of RAM (compressed swap in RAM, used first), plus a disk swap file equal to RAM at lower priority. Every Virtual Space may use swap: the restricted `spaces` project forbids `limits.memory.swap`, so a per-space switch is not possible (open question for the Owner).
12. **Host hardening.** SSH accepts keys only, with root login and password login off. The firewall allows only 22, 80 and 443 in from outside; the internal Incus bridge also gets DNS (Domain Name System), DHCP (Dynamic Host Configuration Protocol) and the Incus API on 8443. NixOS upgrades nightly, and reboots at 04:00 Owner time when the kernel changed. No fail2ban.
13. **The Control Space is limited to Virtual Spaces.** It holds an Incus client certificate restricted to the Virtual Space projects, so it can't change the Host. Host changes go through this repo, and the Owner applies them with `nixos-rebuild`.
14. **The Personal Space is separate from the Control Space.** It has no powers over other Virtual Spaces.
15. **GitHub access uses a deploy key** generated inside the Control Space and scoped to this repo.
16. **Agents use Claude from Anthropic.**
17. **The Control Space runs OpenCode on a Claude subscription.** OpenCode's "Claude Agent" provider (OpenCode 2.2.3 or later) drives a signed-in Claude Code CLI, so Claude Code is installed there too and works as a fallback.
18. **The Owner may build a custom OpenCode desktop app for an unsupported desktop OS.** The build runs in the Personal Space. It pins the newest Electron that still supports that OS, and the Owner finishes signing and installing it on the desktop.
19. **Preview addresses are `<name>--<project>.previews.<domain>`.** `<name>` is a label or a commit hash. One wildcard DNS record pair covers all of them: `*.previews` A and AAAA. Caddy issues a certificate per name when a Preview is added, and every Preview has a password by default.
20. **File transfer uses SFTP (SSH File Transfer Protocol)** through an SSH port forward to the target Virtual Space. No Virtual Space's SSH port is exposed publicly.
21. **Staging Site addresses are `<name>--<project>.stagings.<domain>`.** The wildcard pair is `*.stagings` A and AAAA. A client's own subdomain, pointed at the server with a CNAME record, is used when the client asks.
22. **Backups are chosen per Virtual Space.** When creating a Virtual Space, the agent always asks the Owner for its backup policy. The default it offers is a snapshot before any agent change, nightly snapshots kept 7 days, and the provider's whole-server backup.
23. **Teardown.** Deleting a Virtual Space is one documented operation that also removes its Caddy routes and firewall rules. Removing everything is a Factory Reset.
24. **Auto-Sleep is the default** for every Virtual Space except the Control, Personal and Edge Spaces.
25. **Auto-Sleep uses stock Sablier with its systemd provider.** Sablier has no Incus provider as of v1.21 (November 2026). Sablier runs in the Control Space. Each sleeping Virtual Space gets a systemd unit there that wraps `incus start` and `incus stop`, stays "activating" until the app passes its health check, and exits if the Virtual Space stops by other means. The Edge Space's Caddy, through Sablier's Caddy module, may reach only Sablier's port. Password checks run before Sablier, so unauthenticated requests never wake a Virtual Space. See [ADR 0002](../__this-project/decisions/0002-sablier-systemd-bridge-for-auto-sleep.md).
26. **Auto-Sleep defaults.** A Virtual Space sleeps after 41 minutes without requests. Browsers get a "starting" page, and API or webhook Virtual Spaces wait for the app instead. Each Virtual Space can override both.
27. **Scheduled work never lives in a sleeping Virtual Space.** An app with background or scheduled jobs is split: only the public-facing part gets Auto-Sleep, and the job runner is a separate always-on Virtual Space.
28. **Address labels.** `<name>` is at least 3 characters (letters, digits, hyphens), `<project>` uses only letters and digits, and the whole `<name>--<project>` label is at most 63 characters.
29. **Shared Service Spaces sleep when all their consumers sleep.** Consumer units declare `Requires=` on the shared unit, which is marked `StopWhenUnneeded=yes`. Waking a consumer wakes its Shared Service Spaces first, and systemd stops a Shared Service Space once no consumer unit is running. This is part of the first implementation.
30. **No Sablier fork.** A native Incus provider is an optional upstream contribution for later.

31. **Names.** Server Rooms are now called Virtual Spaces, the Scratchpad Room is the Personal Space, and the other kinds became Control, Edge, Shared Service and Stopped Spaces (2026-11-30). Code and command names followed on 2026-12-01: the command is `space`, the Incus project is `spaces` and the Scratchpad Room instance is `personal`. No Host was bootstrapped before the rename. A Host that was would keep its `rooms` project and `scratchpad` instance, so rebuild it from a fresh bootstrap.
32. **Every Virtual Space has a unique name** that follows the address label rules in item 28.
33. **A Virtual Space is a system container or an app container.** A system container runs a whole distribution with its init system. An app container runs one OCI (Open Container Initiative) image directly, which Incus supports from 6.3. Both share the Host kernel and get the same caps, snapshots and clean deletion.
34. **Agents get Scratch Spaces for trials.** They are Incus ephemeral instances, so stopping one deletes it, and a Host reboot clears them. They never Auto-Sleep, skip the backup question with a fixed "no backups" policy, can reach the internet but nothing else can reach them, get no Previews, and are never promoted into lasting Virtual Spaces.
35. **Leases.** The agent sets a Scratch Space's Lease when it creates one (default 90 minutes, at most 24 hours) and can extend it. Every command run through the Virtual Space command restarts the Lease. A timer in the Control Space deletes Scratch Spaces whose Lease ran out every 5 minutes, using the normal delete. Watching CPU use was rejected because it can't tell a hung process from real work.
36. **A RAM budget, not a count.** The agent asks for CPU, RAM and disk per Scratch Space (defaults 2 CPUs, 4 GB, 20 GB). Creating one is refused only if all Scratch Spaces together would pass 50% of the Host's RAM, or the storage pool lacks space. CPU is shared, not reserved. The budget lives in the per-server file.
37. **Boosts.** Incus changes a running container's caps without a restart, so any Virtual Space can get a Boost that reverts after a set time.
38. **Templates** are install scripts in this repo. The first space that asks for one builds it and caches it as an Incus image. Cached images rebuild weekly and are removed after 30 days unused. The spaces project keeps its own images (`features.images`), so the restricted Control Space can publish and delete them. See [templates.md](templates.md).
39. **Copying between spaces** goes through the Control Space with Incus file transfer, so no network rule opens between spaces.
40. **Agents get a guide, not a rulebook.** A short file (under about 60 lines), loaded into every OpenCode and Claude Code thread in the Control Space, lays out the options and when each fits: Scratch Space kind, one or several per thread, Templates, a Boost or a separate build space, and splitting a project into run, development and build spaces. The agent decides case by case. The Virtual Space command enforces the few hard limits. One Scratch Space per thread is the default, and the agent deletes its spaces when it reports the work as finished.
41. **Two private networks with different jobs.** Tailscale (free Personal plan) joins the Owner's existing tailnet, so older setups keep reaching the server. NetBird, with a self-hosted management server, is the main private way in for new work: OpenCode, T3 Code, SSH and SFTP. The current Tailscale Mac apps need macOS 13, and NetBird's Mac client still supports macOS 12. (2026-12-02)
42. **VPN clients run inside Virtual Spaces, never on the Host.** Both clients run in the Control Space by default, and other Virtual Spaces can opt in. The Host's SSH stays on public port 22, so a VPN outage can't lock the Owner out.
43. **The NetBird management server has its own always-on Virtual Space.** It never Auto-Sleeps. The Edge Space's Caddy serves it on 443, and Incus forwards UDP 3478 (STUN, which can't be proxied) from the Host straight to it. The Host firewall opens UDP 3478 too.
44. **T3 Code runs as a web app in the Control Space.** It is built from source, with its telemetry off, and reached over NetBird. Its desktop app needs macOS 13 (Electron 44).
45. **Telemetry is off for every tool the template installs** (T3 Code, Tailscale, NetBird, OpenCode, Claude Code), wherever turning it off doesn't break the tool. With Tailscale's logs off, Tailscale support can't debug the server's devices.
46. **The Personal Space runs Ubuntu 26.04** so the Owner has one familiar place to work by hand. A second Personal Space running NixOS may come later.

## Open

- None. The design is signed off.
