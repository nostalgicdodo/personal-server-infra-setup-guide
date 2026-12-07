# Manual checklist

The VM test (`tests/host-baseline.nix`) covers everything it can. These steps need the real server, real accounts or a person, so the Owner works through them after [installing the Host](install.md) on a new server.

1. **DNS**: `*.previews` and `*.stagings` A and AAAA records point at the server.
2. **Certificates**: a real Preview gets a Let's Encrypt certificate.
3. **Claude sign-in**: Claude Code signs in inside the Control Space, and OpenCode's Claude Agent provider answers. See [agents.md](agents.md).
4. **Deploy key**: the Control Space pushes to this repo with its deploy key.
5. **SFTP**: ForkLift transfers a file to a Virtual Space over SFTP. See [sftp.md](sftp.md).
6. **Provider snapshot**: take one after the bootstrap.
7. **Space guide**: in the Control Space, `cd /tmp`, start a new thread in Claude Code and another in OpenCode, and ask each "How do I get a Scratch Space for a trial?". Each should answer from the guide (one Scratch Space per thread, a note naming the thread, `space create`) without reading any file first.
