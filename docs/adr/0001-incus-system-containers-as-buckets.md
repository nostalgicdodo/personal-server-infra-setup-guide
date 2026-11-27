# Buckets are Incus unprivileged system containers

Budget VPS (Virtual Private Server) plans often turn off nested virtualization; the first target, Hostinger KVM 8, does. So the template can't count on per-Bucket virtual machines, Firecracker or Kata Containers, and every Bucket shares the Host kernel. We chose Incus unprivileged system containers. Each Bucket is then one named unit with hard CPU, memory, swap and process caps (`limits.cpu`, `limits.memory`, `limits.memory.swap`, `limits.processes`), snapshots, and stop and delete as single operations. Projects may still run Docker or Podman inside a Bucket.

## Considered Options

- Rootless Podman with one Linux user per Bucket: lighter, but a Bucket becomes a loose set of containers, and resource caps depend on systemd user slices.
- systemd-nspawn: built into systemd, but its tooling for limits and lifecycle is thinner.
- Firecracker, Kata Containers or full VMs: not possible without nested virtualization.

## Consequences

Buckets share the Host kernel, so a kernel exploit can cross Buckets. Kernel patching is part of the Host Baseline. Buckets that run untrusted code may add gVisor, which needs no KVM (Kernel-based Virtual Machine).
