# Auto-Sleep drives Incus through Sablier's systemd provider

Sablier (v1.21, November 2026) has no Incus provider, and its providers are compiled in, so a native one would mean maintaining a fork. Instead, stock Sablier runs in the Control Space with its systemd provider. Each sleeping Virtual Space gets a systemd unit there that wraps `incus start` and `incus stop` against the restricted Incus API. systemd then supplies readiness (the unit stays "activating" until the app's health check passes), drift handling (the unit exits when the Virtual Space stops by other means) and Shared Service lifecycle (`Requires=` plus `StopWhenUnneeded=yes`).

## Considered Options

- Native Incus provider in a Sablier fork: about 900 lines of Go plus tests, modelled on the Proxmox LXC provider. Rejected because of the maintenance cost if upstream never merges it.
- Our own waker service: more code, and less tested than Sablier.
- Sablier's systemd provider on the Host: breaks the Host Baseline rule.

## Consequences

The Control Space must use a systemd-based image (Ubuntu or Debian, not Alpine). The unit state is a proxy for the Virtual Space state, so the units must watch the Virtual Space rather than trust their own start.
