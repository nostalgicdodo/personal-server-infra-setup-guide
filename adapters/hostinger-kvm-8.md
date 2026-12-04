# Hostinger KVM 8

Last checked: 2026-11-27.

| Item | Value | Source |
|---|---|---|
| CPU | 8 vCPU (virtual CPUs), shared, AMD EPYC in recent tests | [VPSBenchmarks](https://www.vpsbenchmarks.com/hosters/hostinger/plans/kvm-8) |
| RAM | 32 GB | same |
| Disk | 400 GB NVMe | same |
| Transfer | 32 TB per month | same |
| Nested virtualization | Off. "Nested virtualization is not supported on Hostinger Virtual Private Server (VPS) hosting plans." | [Hostinger](https://www.hostinger.com/support/?p=431) |
| OS templates | Includes NixOS 26.05, Debian 12 and 13, Ubuntu 22.04, 24.04 and 26.04 | [Hostinger](https://www.hostinger.com/support/1583571-what-are-the-available-operating-systems-for-vps-at-hostinger/) |

## Install

Follow [docs/install.md](../docs/install.md). In hPanel, pick NixOS 26.05 under **OS & Panel → Operating System** and add your SSH key.

## Factory Reset

hPanel: **VPS → Manage → OS & Panel → Operating System → Reinstall** (or **Change OS**). This deletes all data and the snapshot. Backups are kept. Source: [Hostinger](https://www.hostinger.com/support/4965922-how-to-change-the-operating-system-of-your-vps-at-hostinger/).

## Snapshots and backups

One snapshot at a time, deleted after 20 days. Weekly automatic backups by default, and two of each kind are kept. Restoring takes 10 minutes to a few hours. Source: [Hostinger](https://www.hostinger.com/support/1583232-how-to-back-up-or-restore-a-vps-server/).

Take a snapshot right after the bootstrap finishes.

## Console

hPanel's Overview page has a browser-based **Web console**. Use it when SSH is broken. Source: [Hostinger](https://www.hostinger.com/support/5726606-how-to-use-the-vps-dashboard-in-hostinger/).

## Automation

The Hostinger API can recreate the VPS with a post-install script of up to 48 KB, run as root right after install (`/post_install`, log in `/post_install.log`). cloud-init is installed, but hPanel has no user-data field. The template doesn't use the API by default, because an API token can wipe the VPS. Sources: [post-install scripts](https://www.hostinger.com/support/11080657-using-post-install-scripts-with-hostinger-api/), [cloud-init](https://www.hostinger.com/support/9553229-understanding-cloud-init-on-hostinger-vps/).
