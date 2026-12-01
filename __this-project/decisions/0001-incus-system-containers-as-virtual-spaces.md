# Virtual Spaces are Incus unprivileged system containers

Budget VPS (Virtual Private Server) plans often turn off nested virtualization; the first target, Hostinger KVM 8, does. So the template can't count on per-space virtual machines, Firecracker or Kata Containers, and every Virtual Space shares the Host kernel. We chose Incus unprivileged system containers. Each Virtual Space is then one named unit with hard CPU, memory, swap and process caps (`limits.cpu`, `limits.memory`, `limits.memory.swap`, `limits.processes`), snapshots, and stop and delete as single operations. Projects may still run Docker or Podman inside a Virtual Space.

## Considered Options

- Rootless Podman with one Linux user per Virtual Space: lighter, but a Virtual Space becomes a loose set of containers, and resource caps depend on systemd user slices.
- systemd-nspawn: built into systemd, but its tooling for limits and lifecycle is thinner.
- Firecracker, Kata Containers or full VMs: not possible without nested virtualization.

## Consequences

Virtual Spaces share the Host kernel, so a kernel exploit can cross Virtual Spaces. Kernel patching is part of the Host Baseline. Virtual Spaces that run untrusted code may add gVisor, which needs no KVM (Kernel-based Virtual Machine).
