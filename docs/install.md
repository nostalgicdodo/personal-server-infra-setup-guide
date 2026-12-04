# Install the Host

From a fresh NixOS install at your provider to a running Host with its Control, Personal and Edge Spaces. Your provider's adapter in [adapters/](../adapters/) lists anything specific to your plan. When you finish, work through the [manual checklist](manual-checklist.md).

You need an SSH key on your computer. `cat ~/.ssh/id_ed25519.pub` shows its public half. If that file doesn't exist, create one with `ssh-keygen -t ed25519`.

## 1. Install NixOS

In your provider's panel, install NixOS 26.05 and give it your SSH public key for root. This wipes the server.

## 2. Log in and clone this repo

```sh
ssh root@<server-ip>
nix-shell -p git --run "git clone https://github.com/<you>/<this-repo>.git /etc/nixos/personal-server"
cd /etc/nixos/personal-server
cp /etc/nixos/hardware-configuration.nix .
cp server.example.nix server.nix
```

## 3. Fill in server.nix

Edit `server.nix` with `nano server.nix`. The `server` options are described in [host/baseline.nix](../host/baseline.nix) and [host/incus.nix](../host/incus.nix).

Keep what the provider's install needs to boot and reach the network. Open `/etc/nixos/configuration.nix` and copy its `boot.loader` lines and any `networking` lines (static addresses, IPv6 routes, name servers) into `server.nix`, replacing the example's `boot.loader.grub.device` line. Leave out `networking.hostName`, users and SSH settings, because the Host Baseline sets those.

Set `diskGiB` from `df -BG /`, not from the plan's advertised size. The storage pool takes three quarters of it and the swap file takes `ramMiB`.

## 4. Try the Host Baseline without making it permanent

```sh
nixos-rebuild test --flake path:/etc/nixos/personal-server#host
```

`test` switches to the new system until the next reboot. The Host Baseline turns off root login over SSH, so keep this root session open and, in a second terminal on your computer, check that your own login works:

```sh
ssh <owner-user>@<server-ip>
sudo true
```

If it fails, reboot the server from the provider's panel. The server comes back on the provider's install, so you can fix `server.nix` and try again.

## 5. Make it permanent

When the login works, run in the root session:

```sh
nixos-rebuild switch --flake path:/etc/nixos/personal-server#host
```

From now on, log in as your Owner user and use `sudo`.

## 6. Run the bootstrap

```sh
sudo server-bootstrap
```

It downloads the Virtual Space image and creates the Control, Personal and Edge Spaces. It's safe to run again. At the end it prints the Control Space's deploy key: add it on GitHub as [agents.md](agents.md) describes.

## 7. Take a provider snapshot

Take one now, so you can return to a freshly bootstrapped Host. Then go on with the [manual checklist](manual-checklist.md).
