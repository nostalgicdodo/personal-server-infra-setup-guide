# Start a space from a Template

A Template is a named set of tools that a new system-container space starts with already installed. Each Template is one install script in [control-space/templates/](../control-space/templates/), such as `node.sh`.

```sh
space templates                      # list Templates and whether each is cached
space create api --template node
space create try1 --template node --scratch --note "thread: try a Node upgrade"
```

- The first create that names a Template builds it: a fresh container from the fixed Ubuntu image runs the script, and the result is cached as an Incus image named `template/<name>` in the spaces project. This takes a few minutes. Every later create from that Template starts in about a second.
- An unknown name is refused with the list of available Templates. App containers can't use a Template, because they run their own OCI image.
- A weekly timer in the Control Space (`template-refresh.timer`) rebuilds each cached Template, so new spaces get current packages. Spaces created earlier keep their own copy and keep working. If a rebuild fails, the old image stays.
- The same timer removes a cached Template that no space was created from for 30 days. The limit is the spaces project key `user.template.unused-after` (a number and s, m, h or d). It is counted from Incus's own last-used time, carried over across rebuilds.
- To add a Template, add `<name>.sh` to `control-space/templates/` and run `server-bootstrap` on the Host. The script runs as root with `sh -e` and needs network access to download packages.
