# Run an app container

A Virtual Space is a system container by default: a whole Ubuntu with its own init system. An app container runs one OCI (Open Container Initiative) image directly, such as `postgres:18`, the way Docker would.

```sh
space create db --kind app --image postgres:18 --memory 1GiB
space create cache --kind app --image ghcr.io/owner/cache:1 --scratch --note "thread: try a cache"
```

- `--image` is a registry reference. With no registry host, it comes from Docker Hub. The first use of a registry adds an Incus remote named `oci-<registry>` in the Control Space.
- The Host downloads the image when the space is created. The Host deletes the image about two minutes after the last space that uses it is gone.
- An app container gets the same caps, disk quota, network rules, Previews, Auto-Sleep and snapshots as a system container. Lasting spaces still ask for a backup policy.
- It has no SSH server and no Owner key. Use `space exec NAME -- COMMAND` if the image has a shell.
- `space list` shows each space's kind: `system` or `app`.
- An app container can't use a [Template](templates.md); its image already holds its tools.
