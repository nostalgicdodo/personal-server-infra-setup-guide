# Personal Server

A template for rented VPS (Virtual Private Server) machines that host personal projects, client staging sites and AI (artificial intelligence) agents, each kept apart from the others and removable without trace.

## Language

### Virtual Spaces

**Virtual Space**:
One isolated unit that owns everything for one purpose, with its own capped share of CPU, RAM and disk. Deleting it leaves no trace on the host.
Every Virtual Space has a unique name. "Space" alone is its short form, and named kinds use it, as in Control Space.
_Avoid_: Server Room and Bucket (former names), room, container, instance, box, sandbox, environment, VM, project space ("project" is an Incus term; say "a project's space"). "Storage bucket" always means the Incus object-storage feature, never a Virtual Space.

**Stopped Space**:
A Virtual Space that keeps its data but holds no CPU or RAM, so those can go to other Virtual Spaces.
_Avoid_: Stopped Room (former name), paused, suspended, off

**Auto-Sleep**:
A Virtual Space policy: stop the Virtual Space after a set idle time and start it again on its next incoming request.
_Avoid_: Scale to zero, hibernate, suspend

**Control Space**:
The one Virtual Space allowed to operate on other Virtual Spaces. It is where AI agents that manage the server run.
_Avoid_: Control Room (former name), admin space, control panel

**Personal Space**:
A stateful Virtual Space where the Owner installs and tries anything by hand. It has no powers over other Virtual Spaces. There are two: `personal` runs Ubuntu and `personal-nixos` runs NixOS.
_Avoid_: Scratchpad Room (former name), playground, sandbox, dev box

**Edge Space**:
The one Virtual Space that receives web traffic from the internet and passes each request to the Virtual Space that serves it.
_Avoid_: Edge Room (former name), proxy space, gateway

**Shared Service Space**:
A Virtual Space whose service other Virtual Spaces use over the network instead of running their own copy. The Edge Space is one.
_Avoid_: Shared Service Room (former name), common space

**Network Space**:
The always-on Virtual Space that runs the Private Network's management server.
_Avoid_: VPN space, NetBird space

**Scratch Space**:
A throwaway Virtual Space that an agent creates for its own trials and deletes when it's done. Stopping it deletes it, and it is deleted on its own once its Lease runs out.
_Avoid_: Experiment Room, ephemeral room, temp space, sandbox. Not the Personal Space, which belongs to the Owner.

**Lease**:
How long a Scratch Space may go unused before it is deleted. Every use of the space starts it again.
_Avoid_: TTL, timeout, expiry

**Boost**:
A temporary rise in a Virtual Space's CPU or RAM caps that reverts on its own after a set time, for example while a build runs.
_Avoid_: Resize, burst, scale-up

**Template**:
A named set of tools that a new Virtual Space can start with already installed, such as "node" or "python".
_Avoid_: Image (the Incus term for what a Template is cached as), recipe, preset, base

**Preview**:
A password-protected public address for a work-in-progress build of a project, shared with others before release.
_Avoid_: Staging, demo, tunnel

**Staging Site**:
A client's site running on the server for review before it goes to the client's production host.
_Avoid_: Preview, test site, dev site

### Private access

**Private Network**:
The self-hosted network that joins the Owner's devices to chosen Virtual Spaces, out of reach of the public internet. It is the main private way in.
_Avoid_: VPN (also describes the Tailnet), mesh, overlay

**Tailnet**:
The Owner's existing Tailscale network, kept so older setups can reach the server.
_Avoid_: Private Network, VPN

### People and places

**Owner**:
The person a server belongs to and who holds its credentials.
_Avoid_: Admin, user, operator

**Host Adapter**:
The written facts about one hosting provider's plan that the design depends on.
_Avoid_: Provider profile, driver, plugin

### Host

**Host**:
The VPS operating system itself, outside every Virtual Space.
_Avoid_: Server (ambiguous with the services inside Virtual Spaces), machine

**Host Baseline**:
The short, written list of things allowed to live on the Host outside any Virtual Space. It is installed and removed as one unit.
_Avoid_: Global install, base layer

**Factory Reset**:
Reinstalling the Host OS from the hosting provider's panel, which erases the whole disk. It is the last resort when the Host itself is in doubt.
_Avoid_: Wipe, rebuild
