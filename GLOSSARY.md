# Personal Server

A template for rented VPS (Virtual Private Server) machines that host personal projects, client staging sites and AI (artificial intelligence) agents, each kept apart from the others and removable without trace.

## Language

### Buckets

**Bucket**:
One isolated unit that owns everything for one purpose, with its own capped share of CPU, RAM and disk. Deleting it leaves no trace on the host.
_Avoid_: Container, instance, box, sandbox, environment, VM. "Storage bucket" always means the Incus object-storage feature, never a Bucket.

**Stopped Bucket**:
A Bucket that keeps its data but holds no CPU or RAM, so those can go to other Buckets.
_Avoid_: Paused, suspended, off

**Auto-Sleep**:
A Bucket policy: stop the Bucket after a set idle time and start it again on its next incoming request.
_Avoid_: Scale to zero, hibernate, suspend

**Control Bucket**:
The one Bucket allowed to operate on other Buckets. It is where AI agents that manage the server run.
_Avoid_: Admin bucket, root bucket, control panel

**Scratchpad Bucket**:
A stateful Bucket where the Owner installs and tries anything by hand. It has no powers over other Buckets.
_Avoid_: Playground, sandbox, dev box

**Edge Bucket**:
The one Bucket that receives web traffic from the internet and passes each request to the Bucket that serves it.
_Avoid_: Proxy bucket, gateway, NGINX bucket

**Shared Service Bucket**:
A Bucket whose service other Buckets use over the network instead of running their own copy. The Edge Bucket is one.
_Avoid_: Common bucket, tool bucket

**Preview**:
A password-protected public address for a work-in-progress build of a project, shared with others before release.
_Avoid_: Staging, demo, tunnel

**Staging Site**:
A client's site running on the server for review before it goes to the client's production host.
_Avoid_: Preview, test site, dev site

### People and places

**Owner**:
The person a server belongs to and who holds its credentials.
_Avoid_: Admin, user, operator

**Host Adapter**:
The written facts about one hosting provider's plan that the design depends on.
_Avoid_: Provider profile, driver, plugin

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
