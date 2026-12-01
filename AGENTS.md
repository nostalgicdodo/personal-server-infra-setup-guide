# Agent instructions

## Agent skills

### Issue tracker

Specs and tickets live in this repo's GitHub Issues. See `env/agents/issue-tracker.md`.

### Triage labels

`needs-triage`, `needs-info`, `ready` (one label for both agent and human work) and `wontfix`. Remove `ready` before or when closing an issue. See `env/agents/triage-labels.md`.

### Domain docs

Single-context: `GLOSSARY.md` at the root, decision records in `__this-project/decisions/`. See `env/agents/domain.md`.

## Host configuration

- `flake.nix` exposes `nixosConfigurations.host`, built from `host/baseline.nix` (the Host Baseline) plus the untracked `server.nix` (this server's values; start from `server.example.nix`). Build it on the Host with `nixos-rebuild switch --flake path:<repo>#host`, because a plain git flake can't see untracked files.
- Before each push, run `nix build .#checks.x86_64-linux.store-paths` (seconds, no KVM). It catches repo files that never reach the Host's closure, which otherwise costs a full CI round.
- The end-to-end NixOS VM test is `tests/host-baseline.nix`. Run it with `nix build .#checks.x86_64-linux.host-baseline` (needs KVM). CI runs it on every pull request and every push to `main`. Later tickets extend this test rather than adding new test seams.

## Server work

You may be running in the Control Space on the server itself. Before you change anything, read:

- `GLOSSARY.md` for the terms (Host, Virtual Space, Control Space, Owner and so on).
- `docs/design.md`, the design log: what was decided and why.
- `__this-project/decisions/` for the decision records.
- `adapters/` for what this server's hosting plan gives and takes away.

The Control Space can manage Virtual Spaces with the `space` command, but it can't change the Host. Host changes go through this repo, and the Owner applies them with `nixos-rebuild`.

Per-server values (domain, Owner user, public keys, disk and RAM sizes) live in the Owner's untracked `server.nix`, not in this repo. If you need one you don't have, ask the Owner. Don't guess it and don't commit it.
