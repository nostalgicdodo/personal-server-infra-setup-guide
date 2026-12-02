# Run agents in the Control Space

The bootstrap installs two agents in the Control Space:

- **OpenCode**, running as a password-protected server (`opencode serve`) that listens only on the Control Space's own localhost, port 4096.
- **Claude Code** (the `claude` command).

The bootstrap stores no Claude or OpenCode sign-in. You sign in yourself, once.

## 1. Give the Control Space write access to this repo

The bootstrap creates a deploy key inside the Control Space and prints its public half at the end of its run. The private half never leaves the Control Space. To see the public half again, run on the Host:

```sh
incus exec control -- cat /root/.ssh/deploy_key.pub
```

On GitHub, open your copy of this repo, then **Settings > Deploy keys > Add deploy key**. Paste the line, tick **Allow write access**, and save. The key works only for this one repo.

## 2. Open a shell in the Control Space

On the Host, find the Control Space's address:

```sh
incus list control -c 4 --format csv
```

On your computer, connect through the Host. Replace `10.150.0.3` with that address, `owner` with your Owner user, and `your-server` with the Host's name or IP address:

```sh
ssh -J owner@your-server root@10.150.0.3
```

Then clone this repo with the deploy key:

```sh
git clone git@github.com:<you>/<this-repo>.git
```

## 3. Sign in to Claude Code

In the Control Space shell, run `claude` and follow its sign-in steps (it shows a link to open on your computer). This uses your Claude subscription.

## 4. Sign in to OpenCode

OpenCode 2.2.3 uses your Claude subscription through its Claude Agent provider, which drives the signed-in Claude Code from step 3.

1. In the Control Space shell, run `claude auth login` if you skipped step 3.
2. Run `opencode`, type `/connect` and pick **Claude Agent**.

## 5. Open the OpenCode web UI on your computer

Read the OpenCode server password on the Host:

```sh
incus exec control -- cat /etc/opencode/env
```

On your computer, open the port forward. Leave this window open while you work:

```sh
ssh -N -J owner@your-server -L 4096:127.0.0.1:4096 root@10.150.0.3
```

Open <http://localhost:4096> in your browser. Sign in with the user `opencode` and the password from `/etc/opencode/env`.

## Scratch Spaces for agent trials

An agent tries things in a Scratch Space, a throwaway Virtual Space that cleans itself up:

```
space create trial-1 --scratch --note "thread: fix login bug" --lease 90m
space exec trial-1 -- uname -a
space push trial-1 ./app /root/app
space extend trial-1 --lease 3h
space stop trial-1
```

- Defaults are 2 CPUs, 4GiB RAM, 20GiB disk and a 90-minute Lease. A Lease can be at most 24 hours.
- All Scratch Spaces together may reserve only the RAM budget, `scratchRamBudgetMiB` in `server.nix` (half the Host's RAM by default). A create that would pass it, or whose disk quota doesn't fit the storage pool, is refused with the RAM and disk still free, so ask for less, reuse a Scratch Space or wait. There is no limit on how many exist.
- `--cpu` is a share of CPU time spread over all cores, not pinned cores.
- Every `space exec` and `space push` starts the Lease again. A long `space exec` keeps it alive while it runs.
- A timer in the Control Space deletes every Scratch Space whose Lease ran out, every 5 minutes. Stopping one deletes it at once, and a Host reboot clears them all.
- A Scratch Space has no backups, never sleeps, gets no Preview or Staging Site, and no other Virtual Space can reach it. It can reach the internet.
- `space list` shows each Scratch Space's note and the time left on its Lease.
