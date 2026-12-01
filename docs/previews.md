# Share a Preview

A Preview gives a Virtual Space's app a password-protected public address: `<name>--<project>.previews.<your domain>`.

1. Point the DNS (Domain Name System) records `*.previews` (A, and AAAA if the Host has IPv6) at the Host.
2. Create the space with the port its app listens on, for example `space create shop --app-port 3000`.
3. In the Control Space, run `space preview add shop demo-1 shop`. It prints the address, the user `preview` and a random password. Pass `--password` to choose one.
4. Remove it with `space preview remove shop demo-1 shop`. Deleting the space removes its Previews too.

`<name>` is at least 3 lowercase letters, digits or hyphens, such as a label or a commit hash. `<project>` uses only lowercase letters and digits. The whole `<name>--<project>` is at most 63 characters.

Changes reach the Edge Space within about 15 seconds. Caddy asks Let's Encrypt for each certificate as soon as the Preview reaches it.

## Staging Sites and client domains

A Staging Site works the same way at `<name>--<project>.stagings.<your domain>`, with the user `staging`. Point `*.stagings` (A, and AAAA if the Host has IPv6) at the Host.

1. In the Control Space, run `space staging add shop acme-1 shop --domain www.client.com`. `--domain` is optional and adds the client's own domain to the same site.
2. Ask the client to add a CNAME record from their domain to the printed address. Caddy gets the certificate once their DNS points at the Host.
3. Remove it with `space staging remove shop acme-1 shop`.
