# Server Rooms are Incus unprivileged system containers

Budget VPS (Virtual Private Server) plans often turn off nested virtualization; the first target, Hostinger KVM 8, does. So the template can't count on per-Server-Room virtual machines, Firecracker or Kata Containers, and every Server Room shares the Host kernel. We chose Incus unprivileged system containers. Each Server Room is then one named unit with hard CPU, memory, swap and process caps (`limits.cpu`, `limits.memory`, `limits.memory.swap`, `limits.processes`), snapshots, and stop and delete as single operations. Projects may still run Docker or Podman inside a Server Room.

## Considered Options

- Rootless Podman with one Linux user per Server Room: lighter, but a Server Room becomes a loose set of containers, and resource caps depend on systemd user slices.
- systemd-nspawn: built into systemd, but its tooling for limits and lifecycle is thinner.
- Firecracker, Kata Containers or full VMs: not possible without nested virtualization.

## Consequences

Server Rooms share the Host kernel, so a kernel exploit can cross Server Rooms. Kernel patching is part of the Host Baseline. Server Rooms that run untrusted code may add gVisor, which needs no KVM (Kernel-based Virtual Machine).
