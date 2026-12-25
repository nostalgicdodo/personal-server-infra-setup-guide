# Virtual Spaces on this server

You run in the Control Space of a personal server. Your own files stay here, but trials, builds and running apps belong in Virtual Spaces, which you manage with the `space` command. Run `space --help` and `space create --help` for every flag and default. This guide covers the options and when each fits; the choice is yours.

## Pick a space for the work

- **Scratch Space**: for trials that can be thrown away. It is deleted when you stop it, or once its Lease runs out, so you never clean up after a crash.
- **Ordinary Virtual Space**: for something that must keep its data, such as a project that runs for weeks. Make one only when the Owner asked for it.
- Either kind runs as a **system container** (a whole distribution, where you install what you need) or an **app container** (one OCI image run directly, such as a database). Pick the app container when an image already does the job.
- A **Template** starts a system container with a set of tools already installed. `space templates` lists them. Use one when it covers what you need; it saves the install time.

## How many spaces

- One Scratch Space per thread by default. Reuse it for every trial in the thread.
- Make a second only when reusing the first would break the trial, for example to test a clean install, to compare two versions side by side, or when a service must run apart from the code that calls it.
- A project can split into a run space, a development space and a build space when they need different caps or must not disturb each other. Keep it in one space when they don't.
- Name each Scratch Space after its job and give it a note that names your thread, so `space list` shows whose it is.

## Heavy work

- A **Boost** raises a space's CPU or RAM caps for a while and reverts on its own. It fits a build that runs now and then in a space that is otherwise small.
- A separate build space fits builds that need a different toolset, or that would slow an app other people are using.
- `space contents copy` moves a file or folder from one space into another, for example a build output into the run space. Spaces can't reach each other over the network, so copy instead.
- `space push` copies from the Control Space into a space, and `space exec` runs a command in one.

## Leases

- Every `space exec`, `space push` and `space contents copy` starts a Scratch Space's Lease again.
- When you expect a long pause, such as waiting for the Owner, extend the Lease with `space extend` first.
- When a Lease runs out, the space and everything in it is gone. Copy out anything worth keeping before you pause.

## When you finish

- When you report the work finished, delete the spaces you made for it with `space delete`, unless the Owner asked to keep one.
- Never use, change or delete a space that another thread made, even when it looks abandoned. `space list` shows each Scratch Space's note.

## Limits the command enforces

These are facts, not choices. The command refuses anything past them and says what is still free.

- A Lease is at most 24 hours, and so is a Boost.
- All Scratch Spaces together may reserve only the server's Scratch RAM budget, and each disk quota must fit the free storage pool. When refused, ask for less, reuse a space or wait.
- A Scratch Space never sleeps, has no backups, gets no Preview or Staging Site, and no other space can reach it. It can reach the internet.
- Only the Owner changes the Host. Propose Host changes in this repo instead.
