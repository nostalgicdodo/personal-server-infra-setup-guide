# Personal Server

A template for rented VPS (Virtual Private Server) machines that host personal projects, client staging sites and AI (artificial intelligence) agents, each kept apart from the others and removable without trace.

## Language

### Server Rooms

**Server Room**:
One isolated unit that owns everything for one purpose, with its own capped share of CPU, RAM and disk. Deleting it leaves no trace on the host.
_Avoid_: Bucket (the former name), container, instance, box, sandbox, environment, VM. Named kinds drop "Server", as in Control Room. "Storage bucket" always means the Incus object-storage feature, never a Server Room.

**Stopped Room**:
A Server Room that keeps its data but holds no CPU or RAM, so those can go to other Server Rooms.
_Avoid_: Paused, suspended, off

**Auto-Sleep**:
A Server Room policy: stop the Server Room after a set idle time and start it again on its next incoming request.
_Avoid_: Scale to zero, hibernate, suspend

**Control Room**:
The one Server Room allowed to operate on other Server Rooms. It is where AI agents that manage the server run.
_Avoid_: Admin room, root room, control panel

**Scratchpad Room**:
A stateful Server Room where the Owner installs and tries anything by hand. It has no powers over other Server Rooms.
_Avoid_: Playground, sandbox, dev box

**Edge Room**:
The one Server Room that receives web traffic from the internet and passes each request to the Server Room that serves it.
_Avoid_: Proxy room, gateway, NGINX room

**Shared Service Room**:
A Server Room whose service other Server Rooms use over the network instead of running their own copy. The Edge Room is one.
_Avoid_: Common room, tool room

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
The VPS operating system itself, outside every Server Room.
_Avoid_: Server (ambiguous with the services inside Server Rooms), machine

**Host Baseline**:
The short, written list of things allowed to live on the Host outside any Server Room. It is installed and removed as one unit.
_Avoid_: Global install, base layer

**Factory Reset**:
Reinstalling the Host OS from the hosting provider's panel, which erases the whole disk. It is the last resort when the Host itself is in doubt.
_Avoid_: Wipe, rebuild
