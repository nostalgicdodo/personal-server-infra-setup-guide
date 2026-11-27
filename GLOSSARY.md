# Personal Server

One rented VPS (Virtual Private Server) that hosts personal projects, client staging sites and AI (artificial intelligence) agents, each kept apart from the others and removable without trace.

## Language

### Buckets

**Bucket**:
One isolated unit that owns everything for one purpose, with its own capped share of CPU, RAM and disk. Deleting it leaves no trace on the host.
_Avoid_: Container, box, sandbox, environment, VM

**Stopped Bucket**:
A Bucket that keeps its data but holds no CPU or RAM, so those can go to other Buckets.
_Avoid_: Paused, suspended, off

**Control Bucket**:
The one Bucket allowed to reach outside itself and operate on the host and on other Buckets. It is where AI agents that manage the server run.
_Avoid_: Admin bucket, root bucket, control panel

**Edge Bucket**:
The one Bucket that receives web traffic from the internet and passes each request to the Bucket that serves it.
_Avoid_: Proxy bucket, gateway, NGINX bucket

**Shared Service Bucket**:
A Bucket whose service other Buckets use over the network instead of running their own copy. The Edge Bucket is one.
_Avoid_: Common bucket, tool bucket

### Host

**Host**:
The VPS operating system itself, outside every Bucket.
_Avoid_: Server (ambiguous with the services inside Buckets), machine

**Host Baseline**:
The short, written list of things allowed to live on the Host outside any Bucket. It is installed and removed as one unit.
_Avoid_: Global install, base layer

**Factory Reset**:
Reinstalling the Host OS from the hosting provider's panel, which erases the whole disk. It is the last resort when the Host itself is in doubt.
_Avoid_: Wipe, rebuild
