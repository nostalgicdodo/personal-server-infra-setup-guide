# Buckets are Incus unprivileged system containers

The hosting provider (Hostinger) turns off nested virtualization, so per-Bucket virtual machines, Firecracker and Kata Containers can't run, and every Bucket has to share the Host kernel. We chose Incus unprivileged system containers. Each Bucket is then one named unit with hard CPU, memory, swap and process caps (`limits.cpu`, `limits.memory`, `limits.memory.swap`, `limits.processes`), snapshots, and stop and delete as single operations. Projects may still run Docker or Podman inside a Bucket.

## Considered Options

- Rootless Podman with one Linux user per Bucket: lighter, but a Bucket becomes a loose set of containers, and resource caps depend on systemd user slices.
- systemd-nspawn: built into systemd, but its tooling for limits and lifecycle is thinner.
- Firecracker, Kata Containers or full VMs: ruled out because nested virtualization is unavailable.

## Consequences

Buckets share the Host kernel, so a kernel exploit can cross Buckets. Kernel patching is part of the Host Baseline. Buckets that run untrusted code may add gVisor, which needs no KVM (Kernel-based Virtual Machine).
