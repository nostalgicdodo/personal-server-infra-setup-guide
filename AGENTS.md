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
