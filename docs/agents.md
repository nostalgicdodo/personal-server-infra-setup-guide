# Run agents in the Control Room

The bootstrap installs two agents in the Control Room:

- **OpenCode**, running as a password-protected server (`opencode serve`) that listens only on the Control Room's own localhost, port 4096.
- **Claude Code** (the `claude` command).

The bootstrap stores no Claude or OpenCode sign-in. You sign in yourself, once.

## 1. Give the Control Room write access to this repo

The bootstrap creates a deploy key inside the Control Room and prints its public half at the end of its run. The private half never leaves the Control Room. To see the public half again, run on the Host:

```sh
incus exec control -- cat /root/.ssh/deploy_key.pub
```

On GitHub, open your copy of this repo, then **Settings > Deploy keys > Add deploy key**. Paste the line, tick **Allow write access**, and save. The key works only for this one repo.

## 2. Open a shell in the Control Room

On the Host, find the Control Room's address:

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

In the Control Room shell, run `claude` and follow its sign-in steps (it shows a link to open on your computer). This uses your Claude subscription.

## 4. Sign in to OpenCode

In the Control Room shell, run `opencode auth login` and pick a provider.

OpenCode 1.19.6, the newest release as of November 2026, has no provider that uses a Claude subscription. Pick a provider with an API key, or use Claude Code for subscription work.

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
