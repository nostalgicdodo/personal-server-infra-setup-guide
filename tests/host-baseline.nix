{ hostBaseline }:
{ pkgs, ... }:
let
  keys = import "${pkgs.path}/nixos/tests/ssh-keys.nix" pkgs;
  ramMiB = 4096;
  diskGiB = 16;
in
{
  name = "host-baseline";
  globalTimeout = 1500;

  nodes.host =
    { config, lib, ... }:
    {
      imports = [ hostBaseline ];

      swapDevices = lib.mkVMOverride (import ../host/swap.nix { inherit config; }).swapDevices;

      server = {
        hostName = "host";
        domain = "test.invalid";
        timeZone = "Europe/Berlin";
        previewCertificates = "internal";
        ownerUser = "owner";
        ownerPublicKeys = [ keys.snakeOilPublicKey ];
        inherit ramMiB;
        inherit diskGiB;
      };

      virtualisation.memorySize = ramMiB;
      virtualisation.diskSize = diskGiB * 1024;
      virtualisation.cores = 2;

      users.users.root.openssh.authorizedKeys.keys = [ keys.snakeOilPublicKey ];
      users.users.${config.server.ownerUser}.initialPassword = "correct-horse";

      environment.systemPackages = [ pkgs.socat pkgs.tcpdump ];
      system.autoUpgrade.enable = pkgs.lib.mkForce false;
    };

  nodes.client =
    { ... }:
    {
      environment.systemPackages = [
        pkgs.nmap
        pkgs.sshpass
        pkgs.curl
      ];
    };

  testScript = ''
    import json
    import re

    def without_terminal_stdin(execute):
        return lambda command, *args, **kwargs: execute(f"exec </dev/null; {command}", *args, **kwargs)

    for machine in machines:
        setattr(machine, "execute", without_terminal_stdin(machine.execute))

    start_all()
    host.wait_for_open_port(22)
    host.wait_for_unit("multi-user.target")
    client.wait_for_unit("multi-user.target")

    client.succeed(
        "install -m 600 ${keys.snakeOilPrivateKey} /root/id",
    )
    ssh_opts = "-o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o ConnectTimeout=10"
    ssh = f"ssh -n {ssh_opts} "

    with subtest("Owner logs in with a key"):
        client.succeed(ssh + "-o BatchMode=yes -i /root/id owner@host true")

    with subtest("root login with a valid key is refused"):
        client.fail(ssh + "-o BatchMode=yes -i /root/id root@host true")

    with subtest("password login is refused"):
        client.fail(
            "sshpass -p correct-horse " + ssh
            + "-o PubkeyAuthentication=no -o PreferredAuthentications=password,keyboard-interactive owner@host true"
        )

    with subtest("only 22, 80 and 443 are reachable"):
        for port in (80, 443, 8080, 5432):
            host.succeed(
                f"systemd-run --unit=listen-{port} socat TCP-LISTEN:{port},fork,reuseaddr SYSTEM:'echo up'"
            )
            host.wait_for_open_port(port)
        scan = client.succeed("nmap -Pn -n -p- -T4 --max-retries 1 --min-rate 5000 -oG - host")
        open_ports = sorted(int(p) for p in re.findall(r"(\d+)/open/tcp", scan))
        assert open_ports == [22, 80, 443], f"open ports: {open_ports}\n{scan}"

    with subtest("swap is 25% of RAM in zram plus a file equal to RAM"):
        host.wait_until_succeeds("test $(swapon --show --noheadings | wc -l) -eq 2")
        mem_total = int(host.succeed("awk '/MemTotal/ {print $2 * 1024}' /proc/meminfo"))
        small, large = sorted(
            int(size) for size in host.succeed("swapon --show=SIZE --bytes --noheadings").split()
        )
        assert abs(small - mem_total / 4) <= mem_total * 0.01, f"zram {small}, RAM {mem_total}"
        assert abs(large - ${toString ramMiB} * 1024 * 1024) <= 64 * 1024, f"swap file {large}"

    def room_state():
        rooms = json.loads(host.succeed("incus list --all-projects --format json"))
        trust = json.loads(host.succeed("incus config trust list --format json"))
        images = json.loads(host.succeed("incus image list --format json"))
        return (
            sorted((r["project"], r["name"], r["status"], json.dumps(r["config"].get("limits.cpu"))) for r in rooms),
            sorted((t["name"], t["restricted"], tuple(t["projects"] or [])) for t in trust),
            len(images),
        )

    def room_config(name):
        return json.loads(host.succeed(f"incus query /1.0/instances/{name}?project=rooms"))

    def room(command):
        return host.succeed(f"incus exec control -n -T -- room {command}")

    def in_room(name, command):
        status, output = host.execute(f"timeout -s KILL 60 incus exec {name} --project rooms -n -T -- sh -c '{command}' 2>&1")
        if status != 0:
            raise Exception(f"{command} in {name} failed with {status}: {output}")
        return output

    with subtest("bootstrap is idempotent"):
        host.wait_for_unit("incus-preseed.service")
        host.succeed("server-bootstrap")
        first = room_state()
        host.succeed("server-bootstrap")
        assert room_state() == first, f"{first}\n!=\n{room_state()}"

    with subtest("the Control Room has OpenCode on localhost only, Claude Code, and a deploy key that stays inside"):
        out = host.succeed("server-bootstrap 2>&1")
        public = host.succeed("incus exec control -n -T -- cat /root/.ssh/deploy_key.pub").strip()
        assert public.startswith("ssh-ed25519 ") and public in out, out
        assert "PRIVATE KEY" not in out, out
        assert host.succeed("incus exec control -n -T -- stat -c %a /root/.ssh/deploy_key").strip() == "600"
        assert host.succeed("incus exec control -n -T -- ssh -G github.com").count("deploy_key") >= 1
        print(host.succeed("incus exec control -n -T -- opencode --version"))
        print(host.succeed("incus exec control -n -T -- claude --version"))
        host.fail("incus exec control -n -T -- test -e /root/.claude/.credentials.json")
        host.fail("incus exec control -n -T -- test -e /root/.local/share/opencode/auth.json")
        host.wait_until_succeeds("incus exec control -n -T -- ss -Hltn 'sport = :4096' | grep -q 4096", timeout=120)
        listeners = host.succeed("incus exec control -n -T -- ss -Hltn 'sport = :4096'")
        assert all(line.split()[3].startswith("127.0.0.1:") for line in listeners.splitlines()), listeners
        code = "curl -s -m 10 -o /dev/null -w '%{http_code}' "
        anonymous = host.succeed(f"incus exec control -n -T -- {code} http://127.0.0.1:4096/global/config")
        signed_in = host.succeed(f"incus exec control -n -T -- sh -c \". /etc/opencode/env && {code} -u opencode:\\$OPENCODE_SERVER_PASSWORD http://127.0.0.1:4096/global/health\"")
        assert (anonymous, signed_in) == ("401", "200"), (anonymous, signed_in, host.execute("incus exec control -n -T -- journalctl -u opencode -n 40 --no-pager")[1])
        control_ip = host.succeed("incus list control -c 4 --format csv").split()[0]
        host.fail(f"timeout 5 bash -c '</dev/tcp/{control_ip}/4096'")

    with subtest("storage pool is one btrfs file of about 75% of the disk"):
        pool = json.loads(host.succeed("incus query /1.0/storage-pools/default"))
        assert pool["driver"] == "btrfs", pool
        assert pool["config"]["size"] == "${toString (diskGiB * 3 / 4)}GiB", pool["config"]
        host.succeed(f"test -f {pool['config']['source']}")

    with subtest("create applies CPU, RAM and process caps and a disk quota"):
        host.succeed(
            "printf '\\n' | incus exec control -- room create web1"
            " --cpu 1 --memory 512MiB --processes 300 --disk 2GiB --app-port 8080"
        )
        web1 = room_config("web1")
        config = web1["config"]
        assert config["limits.cpu"] == "1", config
        assert config["limits.memory"] == "512MiB", config
        assert config["limits.processes"] == "300", config
        assert web1["expanded_devices"]["root"]["size"] == "2GiB", web1["expanded_devices"]
        host.wait_until_succeeds("timeout -s KILL 20 incus exec web1 --project rooms -n -T -- true", timeout=180)
        cpus = in_room("web1", "nproc")
        assert cpus.strip() == "1", cpus

    with subtest("create always asks for a backup policy and stores the answer"):
        refused = host.fail("incus exec control -- room create web2 < /dev/null 2>&1")
        assert "Backup policy for web2" in refused, refused
        host.fail("incus info web2 --project rooms")
        host.succeed("echo none | incus exec control -- room create web2 --memory 512MiB --disk 2GiB")
        assert room_config("web1")["config"]["user.room.backup.nightly-keep-days"] == "7"
        assert room_config("web1")["config"]["user.room.backup.before-change"] == "yes"
        assert room_config("web1")["config"]["user.room.backup.provider"] == "yes"
        assert room_config("web2")["config"]["user.room.backup.nightly-keep-days"] == "0"
        assert room_config("web2")["config"]["user.room.backup.before-change"] == "no"

    with subtest("list shows state, caps, sleep policy and backup policy"):
        try:
            host.wait_until_succeeds("test $(incus list --project rooms -c 4 --format csv | grep -c 10.150.0.) -ge 2", timeout=180)
        except Exception:
            for command in [
                "free -m",
                "incus exec control -n -T -- sh -c 'ps -eo pid,pcpu,rss,comm --sort=-pcpu | head'",
                "cat /var/lib/incus/networks/incusbr0/dnsmasq.leases",
                "journalctl -u incus --no-pager -n 30 | grep -i dnsmasq",
                "incus exec web1 --project rooms -n -T -- sh -c 'networkctl status eth0 --no-pager; journalctl -u systemd-networkd --no-pager -n 30'",
            ]:
                print(command, host.execute(f"timeout -s KILL 30 {command} 2>&1")[1])
            for command in [
                "nft list ruleset | grep -nE 'dport (67|bootps)|sport (67|bootps)|incusbr0' | head -40",
                "incus network acl show room-isolation",
                "journalctl -u edge-sync --no-pager -n 200 | grep -ciE 'acl|rule'",
                "incus exec control -n -T -- systemctl stop opencode",
                "incus exec web1 --project rooms -n -T -- networkctl reconfigure eth0",
            ]:
                print(command, host.execute(f"timeout -s KILL 30 {command} 2>&1")[1])
            def got_address(what):
                status, _ = host.execute("for i in $(seq 1 40); do incus list web1 --project rooms -c 4 --format csv | grep -q 10.150.0. && exit 0; sleep 1; done; exit 1")
                print(f"web1 got an address after {what}:", status == 0)
            got_address("stopping OpenCode and reconfiguring eth0")
            host.execute("systemd-run --unit=dhcp-capture -p RuntimeMaxSec=30 sh -c '/run/current-system/sw/bin/tcpdump -lni any -e -c 30 udp port 67 or udp port 68 > /tmp/dhcp.txt 2>&1'")
            host.execute("sleep 2; timeout -s KILL 20 incus exec web1 --project rooms -n -T -- networkctl reconfigure eth0; sleep 15")
            print("DHCP packets seen on the Host:", host.execute("cat /tmp/dhcp.txt")[1])
            host.execute("timeout -s KILL 30 incus config device override web1 eth0 --project rooms security.acls= 2>&1")
            host.execute("timeout -s KILL 20 incus exec web1 --project rooms -n -T -- networkctl reconfigure eth0")
            got_address("removing the network rules from its eth0")
            host.execute("timeout -s KILL 30 incus network set incusbr0 raw.dnsmasq=log-dhcp")
            host.execute("timeout -s KILL 20 incus exec web2 --project rooms -n -T -- networkctl reconfigure eth0; sleep 20")
            print("ACL updates by edge-sync:", host.execute("journalctl --no-pager | grep -c 'network-acls/room-isolation'")[1])
            print("dnsmasq DHCP log:", host.execute("journalctl --no-pager -n 400 | grep -i 'dnsmasq-dhcp' | grep -v ' read ' | tail -20")[1])
            print("Control Room view:", host.execute("incus exec control -n -T -- sh -c 'ip -4 addr; ip route; ss -lunp' 2>&1")[1])
            raise
        listing = room("list")
        rows = {line.split()[0]: line.split() for line in listing.splitlines()[1:]}
        assert rows["web1"][:8] == ["web1", "Running", "1", "512MiB", "300", "2GiB", "on", "before-change,nightly:7d,provider"], listing
        assert re.fullmatch(r"10\.150\.0\.\d+", rows["web1"][8]), listing
        assert rows["web2"][7] == "none", listing

    with subtest("stop keeps data and frees CPU and RAM; start brings it back"):
        in_room("web1", "echo kept > /root/marker")
        room("stop web1")
        state = json.loads(host.succeed("incus query /1.0/instances/web1/state?project=rooms"))
        assert state["status"] == "Stopped" and state["pid"] == 0 and state["processes"] in (0, -1), state
        room("start web1")
        host.wait_until_succeeds("timeout -s KILL 20 incus exec web1 --project rooms -n -T -- true", timeout=180)
        assert in_room("web1", "cat /root/marker").strip() == "kept"

    with subtest("Owner moves a file to and from a room over SFTP through a port forward via the Host"):
        host.wait_until_succeeds("incus list web1 --project rooms -c 4 --format csv | grep -q 10.150.0.", timeout=120)
        web1_ip = next(line.split()[8] for line in room("list").splitlines() if line.startswith("web1 "))
        client.succeed(f"ssh -n -f -N -o ExitOnForwardFailure=yes -o BatchMode=yes {ssh_opts} -i /root/id -L 2222:{web1_ip}:22 owner@host >/dev/null 2>&1")
        client.succeed("echo round-trip > /tmp/up.txt")
        client.succeed("printf 'put /tmp/up.txt /root/up.txt\\nget /root/up.txt /tmp/down.txt\\n' > /tmp/sftp-batch")
        client.wait_until_succeeds(f"sftp {ssh_opts} -i /root/id -P 2222 -b /tmp/sftp-batch root@localhost", timeout=120)
        assert client.succeed("cat /tmp/down.txt").strip() == "round-trip"
        assert in_room("web1", "cat /root/up.txt").strip() == "round-trip"

    with subtest("the documented port forward opens the OpenCode web UI on the Owner's desktop"):
        control_ip = host.succeed("incus list control -c 4 --format csv").split()[0]
        jump = f"-o ProxyCommand='ssh {ssh_opts} -i /root/id -W %h:%p owner@host'"
        client.succeed(f"ssh -n -f -N -o ExitOnForwardFailure=yes -o BatchMode=yes {ssh_opts} {jump} -i /root/id -L 4096:127.0.0.1:4096 root@{control_ip} >/dev/null 2>&1")
        password = host.succeed("incus exec control -n -T -- cat /etc/opencode/env").strip().split("=", 1)[1]
        client.wait_until_succeeds(f"curl -sf -m 10 -o /dev/null -u opencode:{password} http://127.0.0.1:4096/global/health", timeout=60)
        assert client.succeed("curl -s -m 10 -o /dev/null -w '%{http_code}' http://127.0.0.1:4096/global/config").strip() == "401"

    with subtest("no room's SSH port is reachable from outside the Host"):
        client.succeed("ip route replace 10.150.0.0/24 via $(getent ahostsv4 host | head -1 | cut -d' ' -f1)")
        client.fail(f"timeout 10 bash -c '</dev/tcp/{web1_ip}/22'")
        client.succeed("ip route del 10.150.0.0/24")

    host_ip = client.succeed("getent ahostsv4 host | head -1 | cut -d' ' -f1").strip()
    preview = "demo-1--shop.previews.test.invalid"
    curl = f"curl -sk -m 10 --resolve {preview}:443:{host_ip}"

    with subtest("Host ports 80 and 443 reach the Edge Room, with no proxy on the Host"):
        host.succeed("systemctl stop listen-80 listen-443")
        host.fail("ss -Hltn '( sport = :80 or sport = :443 )' | grep -q .")

    with subtest("a Preview serves the room's app only with the right password"):
        in_room("web1", "mkdir -p /srv && echo preview-page > /srv/index.html && systemd-run --unit app python3 -m http.server 8080 --directory /srv")
        added = room("preview add web1 demo-1 shop --password s3cret")
        assert f"https://{preview}" in added, added
        client.wait_until_succeeds(f"{curl} -o /dev/null -w '%{{http_code}}' https://{preview}/ | grep -qx 401", timeout=180)
        redirect = client.succeed(f"curl -s -m 10 -o /dev/null -w '%{{http_code}} %{{redirect_url}}' --resolve {preview}:80:{host_ip} http://{preview}/")
        assert redirect.startswith("308 https://"), redirect
        assert "preview-page" in client.wait_until_succeeds(f"{curl} -u preview:s3cret https://{preview}/", timeout=60)
        assert client.succeed(f"{curl} -o /dev/null -w '%{{http_code}}' -u preview:wrong https://{preview}/").strip() == "401"
        issuer = client.succeed(f"{curl} -v -o /dev/null https://{preview}/ 2>&1 | grep -i 'issuer:'")
        assert "Caddy Local Authority" in issuer, issuer

    with subtest("invalid Preview address labels are refused"):
        for name, project in (("ab", "shop"), ("demo-1", "shop-1"), ("demo_1", "shop"), ("a" * 60, "shop"), ("ab-", "shop"), ("a--b", "shop")):
            host.fail(f"incus exec control -n -T -- room preview add web1 {name} {project} --password x")

    with subtest("a Staging Site serves the app at its own address and at the client's domain"):
        staging = "acme-1--site.stagings.test.invalid"
        added = room("staging add web1 acme-1 site --password st4ge --domain www.client.test")
        assert f"https://{staging}" in added and "*.stagings.test.invalid" in added, added
        assert f"www.client.test CNAME {staging}" in added, added
        for address in (staging, "www.client.test"):
            site = f"curl -sk -m 10 --resolve {address}:443:{host_ip} https://{address}/"
            client.wait_until_succeeds(f"{site} -o /dev/null -w '%{{http_code}}' | grep -qx 401", timeout=180)
            assert "preview-page" in client.succeed(f"{site} -u staging:st4ge")
        for name, project in (("ab", "site"), ("acme_1", "site"), ("acme-1", "si-te")):
            host.fail(f"incus exec control -n -T -- room staging add web1 {name} {project} --password x")
        host.fail("incus exec control -n -T -- room staging add web1 acme-2 site --password x --domain 'bad domain'")
        room("staging remove web1 acme-1 site")
        client.wait_until_fails(f"curl -sk -m 10 --resolve www.client.test:443:{host_ip} https://www.client.test/", timeout=120)

    with subtest("rooms cannot reach each other; the Edge Room reaches only the declared app port"):
        host.wait_until_succeeds(f"incus exec edge -n -T -- curl -s -m 5 http://{web1_ip}:8080/ | grep -q preview-page", timeout=60)
        host.fail(f"timeout -s KILL 30 incus exec web2 --project rooms -n -T -- curl -s -m 5 http://{web1_ip}:8080/")
        host.fail(f"timeout -s KILL 30 incus exec web2 --project rooms -n -T -- bash -c '</dev/tcp/{web1_ip}/22'")
        host.fail(f"incus exec edge -n -T -- timeout 5 bash -c '</dev/tcp/{web1_ip}/22'")
        control_ip = host.succeed("incus list control -c 4 --format csv").split()[0]
        host.fail(f"timeout -s KILL 30 incus exec web2 --project rooms -n -T -- bash -c 'timeout 5 bash -c \"</dev/tcp/{control_ip}/22\"'")

    with subtest("removing a Preview removes its route and network rule"):
        room("preview remove web1 demo-1 shop")
        client.wait_until_fails(f"{curl} https://{preview}/", timeout=120)
        host.wait_until_succeeds(f"! incus query /1.0/network-acls/room-isolation | grep -qF '\"{web1_ip}\"'", timeout=60)
        room("preview add web1 demo-2 shop --password s3cret")
        host.wait_until_succeeds(f"incus query /1.0/network-acls/room-isolation | grep -qF '\"{web1_ip}\"'", timeout=60)

    with subtest("Control Room cannot change the Host, the Control Room or the Scratchpad Room"):
        host.fail("incus exec control -n -T -- incus config set core.https_address :9999")
        host.fail("incus exec control -n -T -- incus launch ubuntu/26.04 priv -c security.privileged=true")
        host.fail("incus exec control -n -T -- incus config device add web2 hostroot disk source=/ path=/mnt/host")
        _, hidden = host.execute("incus exec control -n -T -- incus list --project default --format csv -c n 2>&1")
        assert "control" not in hidden.split() and "scratchpad" not in hidden.split(), hidden
        host.fail("incus exec control -n -T -- incus delete --force control")
        host.fail("incus exec control -n -T -- incus delete --force --project default scratchpad")
        host.fail("incus exec control -n -T -- incus delete --force --project default edge")
        host.succeed("incus info control && incus info scratchpad")

    def snapshots(name):
        return [s["name"] for s in json.loads(host.succeed(f"incus query '/1.0/instances/{name}/snapshots?recursion=1&project=rooms'"))]

    with subtest("the default policy takes nightly snapshots that expire"):
        config = room_config("web1")["config"]
        assert config["snapshots.schedule"] == "@daily" and config["snapshots.expiry"] == "7d", config
        host.succeed("incus config set web1 snapshots.schedule='* * * * *' snapshots.expiry=2M --project rooms")
        host.wait_until_succeeds("incus query '/1.0/instances/web1/snapshots?project=rooms' | grep -q nightly-", timeout=180)
        first = next(n for n in snapshots("web1") if n.startswith("nightly-"))
        host.wait_until_succeeds(f"! incus query '/1.0/instances/web1/snapshots?project=rooms' | grep -qF '/{first}?'", timeout=420)
        host.succeed("incus config set web1 snapshots.schedule=@daily snapshots.expiry=7d --project rooms")

    with subtest("the room command snapshots before it changes a room whose policy asks for it"):
        before = set(snapshots("web1"))
        room("set web1 --processes 400 --disk 3GiB")
        taken = set(snapshots("web1")) - before
        assert len(taken) == 1 and next(iter(taken)).startswith("before-set-"), taken
        web1 = room_config("web1")
        assert web1["config"]["limits.processes"] == "400", web1["config"]
        assert web1["expanded_devices"]["root"]["size"] == "3GiB", web1["expanded_devices"]

    with subtest("a room created with no snapshots gets none"):
        assert "snapshots.schedule" not in room_config("web2")["config"], room_config("web2")["config"]
        room("set web2 --processes 400")
        assert snapshots("web2") == [], snapshots("web2")

    with subtest("delete leaves no room, snapshot or storage volume behind"):
        host.succeed("incus snapshot create web1 s0 --project rooms")
        room("delete web1")
        names = [i["name"] for i in json.loads(host.succeed("incus list --project rooms --format json"))]
        assert "web1" not in names, names
        volumes = json.loads(host.succeed("incus storage volume list default --project rooms --format json"))
        assert not [v for v in volumes if v["name"].split("/")[0] == "web1"], volumes
        host.fail("test -e /var/lib/incus/storage-pools/default/containers-snapshots/rooms_web1")
        host.wait_until_succeeds(f"! incus query /1.0/network-acls/room-isolation | grep -qF '\"{web1_ip}\"'", timeout=60)
        client.wait_until_fails(f"curl -sk -m 10 --resolve demo-2--shop.previews.test.invalid:443:{host_ip} https://demo-2--shop.previews.test.invalid/", timeout=120)

    with subtest("Scratchpad Room is always on and has no Incus powers"):
        scratchpad = json.loads(host.succeed("incus query /1.0/instances/scratchpad"))
        assert scratchpad["config"]["boot.autostart"] == "true" and scratchpad["status"] == "Running", scratchpad
        code = host.succeed(
            "incus exec scratchpad -n -T -- curl -sk -o /dev/null -w '%{http_code}' https://10.150.0.1:8443/1.0/instances"
        )
        assert code == "403", code
  '';
}
