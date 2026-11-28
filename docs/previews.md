# Share a Preview

A Preview gives a Server Room's app a password-protected public address: `<name>--<project>.previews.<your domain>`.

1. Point the DNS (Domain Name System) records `*.previews` (A, and AAAA if the Host has IPv6) at the Host.
2. Create the room with the port its app listens on, for example `room create shop --app-port 3000`.
3. In the Control Room, run `room preview add shop demo-1 shop`. It prints the address, the user `preview` and a random password. Pass `--password` to choose one.
4. Remove it with `room preview remove shop demo-1 shop`. Deleting the room removes its Previews too.

`<name>` is at least 3 lowercase letters, digits or hyphens, such as a label or a commit hash. `<project>` uses only lowercase letters and digits. The whole `<name>--<project>` is at most 63 characters.

Changes reach the Edge Room within about 15 seconds. Caddy gets each certificate from Let's Encrypt the first time the address is visited.
