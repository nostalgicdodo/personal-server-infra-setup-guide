{ hostBaseline }:
{ pkgs, ... }:
let
  keys = import "${pkgs.path}/nixos/tests/ssh-keys.nix" pkgs;
  ramMiB = 4096;
  diskGiB = 16;
  registry = "10.150.0.1:5000";
  appImage = pkgs.dockerTools.buildImage {
    name = "web";
    tag = "1";
    copyToRoot = pkgs.buildEnv {
      name = "web-root";
      paths = [
        pkgs.busybox
        (pkgs.writeTextDir "www/index.html" "app-page\n")
      ];
    };
    config.Cmd = [ "/bin/httpd" "-f" "-p" "8080" "-h" "/www" ];
  };
  probeTemplate = pkgs.writeText "probe.sh" ''
    printf '#!/bin/sh\necho probe-%s\n' "$(date +%s%N)" > /usr/local/bin/template-tool
    chmod 0755 /usr/local/bin/template-tool
  '';
in
{
  name = "host-baseline";
  globalTimeout = 2400;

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
        scratchRamBudgetMiB = 5120;
      };

      virtualisation.memorySize = ramMiB;
      virtualisation.diskSize = diskGiB * 1024;
      virtualisation.cores = 2;

      users.users.root.openssh.authorizedKeys.keys = [ keys.snakeOilPublicKey ];
      users.users.${config.server.ownerUser}.initialPassword = "correct-horse";

      environment.systemPackages = [
        pkgs.socat
        pkgs.skopeo
      ];
      services.dockerRegistry = {
        enable = true;
        listenAddress = "0.0.0.0";
        port = 5000;
      };
      environment.etc."containers/registries.conf".text = ''
        [[registry]]
        location = "${registry}"
        insecure = true
      '';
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
      networking.firewall.allowedTCPPorts = [ 9000 ];
    };

  testScript = ''
    import json
    import re
    import time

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

    def space_state():
        spaces = json.loads(host.succeed("incus list --all-projects --format json"))
        trust = json.loads(host.succeed("incus config trust list --format json"))
        images = json.loads(host.succeed("incus image list --format json"))
        return (
            sorted((r["project"], r["name"], r["status"], json.dumps(r["config"].get("limits.cpu"))) for r in spaces),
            sorted((t["name"], t["restricted"], tuple(t["projects"] or [])) for t in trust),
            len(images),
        )

    def space_config(name):
        return json.loads(host.succeed(f"incus query /1.0/instances/{name}?project=spaces"))

    def space(command):
        return host.succeed(f"incus exec control -n -T -- space {command}")

    def in_space(name, command):
        status, output = host.execute(f"timeout -s KILL 60 incus exec {name} --project spaces -n -T -- sh -c '{command}' 2>&1")
        if status != 0:
            raise Exception(f"{command} in {name} failed with {status}: {output}")
        return output

    with subtest("bootstrap is idempotent"):
        host.wait_for_unit("incus-preseed.service")
        host.succeed("server-bootstrap")
        for name in ["control", "personal", "personal-nixos", "edge"]:
            host.fail(f"incus exec {name} -n -T -- systemctl is-failed -q systemd-networkd-wait-online.service")
        limits = {n: json.loads(host.succeed(f"incus query /1.0/instances/{n}"))["config"] for n in ("control", "edge")}
        assert [(c["limits.cpu"], c["limits.memory"]) for c in limits.values()] == [("4", "8GiB"), ("2", "2GiB")], limits
        first = space_state()
        host.succeed("server-bootstrap")
        assert space_state() == first, f"{first}\n!=\n{space_state()}"

    with subtest("the Control Space has OpenCode on localhost only, Claude Code, and a deploy key that stays inside"):
        guides = ["/root/.claude/CLAUDE.md", "/root/.config/opencode/AGENTS.md"]
        host.succeed(f"incus exec control -n -T -- sh -c 'echo stale | tee {' '.join(guides)}'")
        out = host.succeed("server-bootstrap 2>&1")
        guide = host.succeed("cat ${../control-space/agent-guide.md}")
        for path in guides:
            assert host.succeed(f"incus exec control -n -T -- cat {path}") == guide, path
        assert len(guide.splitlines()) <= 60 and not re.search(r" --(?!help)", guide), guide
        usage = host.succeed("incus exec control -n -T -- space --help")
        for command in set(re.findall(r"`space (\w[\w-]*)", guide)):
            assert re.search(rf"^    {command}\b", usage, re.M), (command, usage)
        public = host.succeed("incus exec control -n -T -- cat /root/.ssh/deploy_key.pub").strip()
        assert public.startswith("ssh-ed25519 ") and public in out, out
        assert "PRIVATE KEY" not in out, out
        assert host.succeed("incus exec control -n -T -- stat -c %a /root/.ssh/deploy_key").strip() == "600"
        assert host.succeed("incus exec control -n -T -- ssh -G github.com").count("deploy_key") >= 1
        assert "2.2.3" in host.succeed("incus exec control -n -T -- opencode --version")
        print(host.succeed("incus exec control -n -T -- claude --version"))
        host.fail("incus exec control -n -T -- test -e /root/.claude/.credentials.json")
        host.fail("incus exec control -n -T -- test -e /root/.local/share/opencode/auth.json")
        host.wait_until_succeeds("incus exec control -n -T -- ss -Hltn 'sport = :4096' | grep -q 4096", timeout=120)
        listeners = host.succeed("incus exec control -n -T -- ss -Hltn 'sport = :4096'")
        assert all(line.split()[3].startswith("127.0.0.1:") for line in listeners.splitlines()), listeners
        code = "curl -s -m 10 -o /dev/null -w '%{http_code}' "
        anonymous = host.succeed(f"incus exec control -n -T -- {code} http://127.0.0.1:4096/api/config")
        signed_in = host.succeed(f"incus exec control -n -T -- sh -c \". /etc/opencode/env && {code} -u opencode:\\$OPENCODE_SERVER_PASSWORD http://127.0.0.1:4096/api/config\"")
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
            "printf '\\n' | incus exec control -- space create web1"
            " --cpu 1 --memory 512MiB --processes 300 --disk 2GiB --app-port 8080"
        )
        web1 = space_config("web1")
        config = web1["config"]
        assert config["limits.cpu"] == "1", config
        assert config["limits.memory"] == "512MiB", config
        assert config["limits.processes"] == "300", config
        assert web1["expanded_devices"]["root"]["size"] == "2GiB", web1["expanded_devices"]
        host.wait_until_succeeds("timeout -s KILL 20 incus exec web1 --project spaces -n -T -- true", timeout=180)
        cpus = in_space("web1", "nproc")
        assert cpus.strip() == "1", cpus

    with subtest("create always asks for a backup policy and stores the answer"):
        refused = host.fail("incus exec control -- space create web2 < /dev/null 2>&1")
        assert "Backup policy for web2" in refused, refused
        host.fail("incus info web2 --project spaces")
        host.succeed("echo none | incus exec control -- space create web2 --memory 512MiB --disk 2GiB")
        assert space_config("web1")["config"]["user.space.backup.nightly-keep-days"] == "7"
        assert space_config("web1")["config"]["user.space.backup.before-change"] == "yes"
        assert space_config("web1")["config"]["user.space.backup.provider"] == "yes"
        assert space_config("web2")["config"]["user.space.backup.nightly-keep-days"] == "0"
        assert space_config("web2")["config"]["user.space.backup.before-change"] == "no"

    with subtest("list shows state, caps, sleep policy and backup policy"):
        host.wait_until_succeeds("test $(incus list --project spaces -c 4 --format csv | grep -c 10.150.0.) -ge 2", timeout=180)
        listing = space("list")
        rows = {line.split()[0]: line.split() for line in listing.splitlines()[1:]}
        assert rows["web1"][:9] == ["web1", "system", "Running", "1", "512MiB", "300", "2GiB", "on", "before-change,nightly:7d,provider"], listing
        assert re.fullmatch(r"10\.150\.0\.\d+", rows["web1"][9]), listing
        assert rows["web2"][8] == "none", listing

    with subtest("stop keeps data and frees CPU and RAM; start brings it back"):
        in_space("web1", "echo kept > /root/marker")
        space("stop web1")
        state = json.loads(host.succeed("incus query /1.0/instances/web1/state?project=spaces"))
        assert state["status"] == "Stopped" and state["pid"] == 0 and state["processes"] in (0, -1), state
        space("start web1")
        host.wait_until_succeeds("timeout -s KILL 20 incus exec web1 --project spaces -n -T -- true", timeout=180)
        assert in_space("web1", "cat /root/marker").strip() == "kept"

    with subtest("Owner moves a file to and from a space over SFTP through a port forward via the Host"):
        host.wait_until_succeeds("incus list web1 --project spaces -c 4 --format csv | grep -q 10.150.0.", timeout=120)
        web1_ip = next(line.split()[9] for line in space("list").splitlines() if line.startswith("web1 "))
        client.succeed(f"ssh -n -f -N -o ExitOnForwardFailure=yes -o BatchMode=yes {ssh_opts} -i /root/id -L 2222:{web1_ip}:22 owner@host >/dev/null 2>&1")
        client.succeed("echo round-trip > /tmp/up.txt")
        client.succeed("printf 'put /tmp/up.txt /root/up.txt\\nget /root/up.txt /tmp/down.txt\\n' > /tmp/sftp-batch")
        client.wait_until_succeeds(f"sftp {ssh_opts} -i /root/id -P 2222 -b /tmp/sftp-batch root@localhost", timeout=120)
        assert client.succeed("cat /tmp/down.txt").strip() == "round-trip"
        assert in_space("web1", "cat /root/up.txt").strip() == "round-trip"

    with subtest("the documented port forward opens the OpenCode web UI on the Owner's desktop"):
        control_ip = host.succeed("incus list control -c 4 --format csv").split()[0]
        jump = f"-o ProxyCommand='ssh {ssh_opts} -i /root/id -W %h:%p owner@host'"
        client.succeed(f"ssh -n -f -N -o ExitOnForwardFailure=yes -o BatchMode=yes {ssh_opts} {jump} -i /root/id -L 4096:127.0.0.1:4096 root@{control_ip} >/dev/null 2>&1")
        password = host.succeed("incus exec control -n -T -- cat /etc/opencode/env").strip().split("=", 1)[1]
        client.wait_until_succeeds(f"curl -sf -m 10 -o /dev/null -u opencode:{password} http://127.0.0.1:4096/api/config", timeout=60)
        assert client.succeed("curl -s -m 10 -o /dev/null -w '%{http_code}' http://127.0.0.1:4096/api/config").strip() == "401"

    with subtest("no space's SSH port is reachable from outside the Host"):
        client.succeed("ip route replace 10.150.0.0/24 via $(getent ahostsv4 host | head -1 | cut -d' ' -f1)")
        client.fail(f"timeout 10 bash -c '</dev/tcp/{web1_ip}/22'")
        client.succeed("ip route del 10.150.0.0/24")

    host_ip = client.succeed("getent ahostsv4 host | head -1 | cut -d' ' -f1").strip()
    preview = "demo-1--shop.previews.test.invalid"
    curl = f"curl -sk -m 10 --resolve {preview}:443:{host_ip}"

    with subtest("Host ports 80 and 443 reach the Edge Space, with no proxy on the Host"):
        host.succeed("systemctl stop listen-80 listen-443")
        host.fail("ss -Hltn '( sport = :80 or sport = :443 )' | grep -q .")

    with subtest("a Preview serves the space's app only with the right password"):
        in_space("web1", "mkdir -p /srv && echo preview-page > /srv/index.html && systemd-run --unit app python3 -m http.server 8080 --directory /srv")
        added = space("preview add web1 demo-1 shop --password s3cret")
        assert f"https://{preview}" in added, added
        client.wait_until_succeeds(f"{curl} -o /dev/null -w '%{{http_code}}' https://{preview}/ | grep -qx 401", timeout=180)
        redirect = client.succeed(f"curl -s -m 10 -o /dev/null -w '%{{http_code}} %{{redirect_url}}' --resolve {preview}:80:{host_ip} http://{preview}/")
        assert redirect.startswith("308 https://"), redirect
        client.wait_until_succeeds(f"{curl} -u preview:s3cret https://{preview}/ | grep -q preview-page", timeout=120)
        assert client.succeed(f"{curl} -o /dev/null -w '%{{http_code}}' -u preview:wrong https://{preview}/").strip() == "401"
        issuer = client.succeed(f"{curl} -v -o /dev/null https://{preview}/ 2>&1 | grep -i 'issuer:'")
        assert "Caddy Local Authority" in issuer, issuer

    with subtest("invalid Preview address labels are refused"):
        for name, project in (("ab", "shop"), ("demo-1", "shop-1"), ("demo_1", "shop"), ("a" * 60, "shop"), ("ab-", "shop"), ("a--b", "shop")):
            host.fail(f"incus exec control -n -T -- space preview add web1 {name} {project} --password x")

    with subtest("a Staging Site serves the app at its own address and at the client's domain"):
        staging = "acme-1--site.stagings.test.invalid"
        added = space("staging add web1 acme-1 site --password st4ge --domain www.client.test")
        assert f"https://{staging}" in added and "*.stagings.test.invalid" in added, added
        assert f"www.client.test CNAME {staging}" in added, added
        for address in (staging, "www.client.test"):
            site = f"curl -sk -m 10 --resolve {address}:443:{host_ip} https://{address}/"
            client.wait_until_succeeds(f"{site} -o /dev/null -w '%{{http_code}}' | grep -qx 401", timeout=180)
            client.wait_until_succeeds(f"{site} -u staging:st4ge | grep -q preview-page", timeout=60)
        for name, project in (("ab", "site"), ("acme_1", "site"), ("acme-1", "si-te")):
            host.fail(f"incus exec control -n -T -- space staging add web1 {name} {project} --password x")
        host.fail("incus exec control -n -T -- space staging add web1 acme-2 site --password x --domain 'bad domain'")
        space("staging remove web1 acme-1 site")
        client.wait_until_fails(f"curl -sk -m 10 --resolve www.client.test:443:{host_ip} https://www.client.test/", timeout=120)

    with subtest("spaces cannot reach each other; the Edge Space reaches only the declared app port"):
        host.wait_until_succeeds(f"incus exec edge -n -T -- curl -s -m 5 http://{web1_ip}:8080/ | grep -q preview-page", timeout=60)
        host.fail(f"timeout -s KILL 30 incus exec web2 --project spaces -n -T -- curl -s -m 5 http://{web1_ip}:8080/")
        host.fail(f"timeout -s KILL 30 incus exec web2 --project spaces -n -T -- bash -c '</dev/tcp/{web1_ip}/22'")
        host.fail(f"incus exec edge -n -T -- timeout 5 bash -c '</dev/tcp/{web1_ip}/22'")
        control_ip = host.succeed("incus list control -c 4 --format csv").split()[0]
        host.fail(f"timeout -s KILL 30 incus exec web2 --project spaces -n -T -- bash -c 'timeout 5 bash -c \"</dev/tcp/{control_ip}/22\"'")

    with subtest("removing a Preview removes its route and network rule"):
        space("preview remove web1 demo-1 shop")
        client.wait_until_fails(f"{curl} https://{preview}/", timeout=120)
        host.wait_until_succeeds(f"! incus query /1.0/network-acls/space-isolation | grep -qF '\"{web1_ip}\"'", timeout=60)
        space("preview add web1 demo-2 shop --password s3cret")
        host.wait_until_succeeds(f"incus query /1.0/network-acls/space-isolation | grep -qF '\"{web1_ip}\"'", timeout=60)

    def diagnose(name):
        print(host.execute(
            f"incus exec control -n -T -- sh -c 'systemctl status space-{name}; journalctl -u sablier -u space-{name} -n 60 --no-pager' 2>&1;"
            " incus list --project spaces; incus file pull edge/etc/caddy/Caddyfile -;"
            f" incus info {name} --project spaces --show-log 2>&1 | tail -40"
        )[1])

    def unit_state(name):
        return host.succeed(f"incus exec control -n -T -- systemctl is-active space-{name}.service || true").strip()

    def nap_status():
        return host.succeed("incus list nap --project spaces -c s --format csv").strip()

    nap = "sleepy--shop.previews.test.invalid"
    nap_curl = f"curl -sk -m 20 --resolve {nap}:443:{host_ip}"

    with subtest("Auto-Sleep is on by default and never applies to the Control, Personal or Edge Spaces"):
        for name in ("control", "personal", "personal-nixos", "edge"):
            config = json.loads(host.succeed(f"incus query /1.0/instances/{name}"))["config"]
            assert config["user.space.sleep"] == "off", (name, config)
        units = host.succeed("incus exec control -n -T -- systemctl list-unit-files 'space-*.service' --no-legend")
        assert sorted(u for u in units.split() if u.startswith("space-")) == ["space-web1.service", "space-web2.service"], units
        assert space_config("web2")["config"]["user.space.sleep"] == "on"

    with subtest("an idle space stops after its timeout and a browser request shows the starting page, then the app"):
        host.succeed(
            "printf '\\n' | incus exec control -- space create nap"
            " --memory 512MiB --disk 2GiB --app-port 8080 --sleep-after 20m"
        )
        host.wait_until_succeeds("timeout -s KILL 20 incus exec nap --project spaces -n -T -- true", timeout=180)
        try:
            host.wait_until_succeeds("incus list nap --project spaces -c 4 --format csv | grep -q 10.150.0.", timeout=90)
        except Exception:
            diagnose("nap")
            raise
        in_space(
            "nap",
            "mkdir -p /srv && echo nap-page > /srv/index.html"
            " && printf \"[Service]\\nExecStartPre=/bin/sleep 20\\nExecStart=python3 -m http.server 8080 --directory /srv\\n"
            "[Install]\\nWantedBy=multi-user.target\\n\" > /etc/systemd/system/app.service"
            " && systemctl daemon-reload && systemctl enable --no-block --now app",
        )
        host.wait_until_succeeds(
            "timeout -s KILL 20 incus exec nap --project spaces -n -T -- python3 -c"
            " \"import urllib.request; urllib.request.urlopen('http://127.0.0.1:8080/')\"",
            timeout=120,
        )
        space("preview add nap sleepy shop --password zz")
        try:
            client.wait_until_succeeds(f"{nap_curl} -u preview:zz https://{nap}/ | grep -q nap-page", timeout=180)
        except Exception:
            diagnose("nap")
            raise
        assert unit_state("nap") == "active", unit_state("nap")
        space("set nap --sleep-after 45s")
        host.wait_until_succeeds("incus file pull edge/etc/caddy/Caddyfile - | grep -q 'session_duration 45s'", timeout=60)
        host.wait_until_succeeds('test "$(systemctl is-active edge-sync.service || true)" = inactive', timeout=60)
        client.succeed(f"{nap_curl} -u preview:zz https://{nap}/ | grep -q nap-page")
        try:
            host.wait_until_succeeds("incus list nap --project spaces -c s --format csv | grep -qx STOPPED", timeout=240)
            host.wait_until_succeeds('test "$(incus exec control -n -T -- systemctl is-active space-nap.service || true)" = inactive', timeout=60)
        except Exception:
            diagnose("nap")
            raise

        code = client.succeed(f"{nap_curl} -o /dev/null -w '%{{http_code}}' https://{nap}/").strip()
        assert code == "401", code
        time.sleep(20)
        assert nap_status() == "STOPPED", nap_status()

        first = client.succeed(f"{nap_curl} -H 'Accept: text/html' -u preview:zz https://{nap}/")
        assert "nap-page" not in first and "nap" in first, first
        codes = []
        for _ in range(90):
            status, page = client.execute(f"{nap_curl} -w '\\n%{{http_code}}' -H 'Accept: text/html' -u preview:zz https://{nap}/")
            codes.append(page.strip().splitlines()[-1] if page.strip() else "none")
            if "nap-page" in page:
                break
            time.sleep(2)
        if "nap-page" not in page or "502" in codes:
            diagnose("nap")
        assert "nap-page" in page, codes
        assert "502" not in codes, codes

    with subtest("a space stopped by hand is reported as stopped, and a held request wakes it once the app is ready"):
        space("set nap --sleep-wait hold --sleep-after 10m")
        host.wait_until_succeeds("incus file pull edge/etc/caddy/Caddyfile - | grep -q blocking", timeout=60)
        host.wait_until_succeeds("incus exec edge -n -T -- systemctl is-active -q caddy", timeout=30)
        host.succeed("incus stop nap --project spaces")
        host.wait_until_succeeds('test "$(incus exec control -n -T -- systemctl is-active space-nap.service || true)" = inactive', timeout=60)
        host.wait_until_succeeds("incus exec control -n -T -- systemctl list-units --all --no-legend space-nap.service | grep -q inactive", timeout=10)
        time.sleep(12)
        held = client.succeed(f"curl -sk -i -m 150 --resolve {nap}:443:{host_ip} -u preview:zz https://{nap}/")
        if "nap-page" not in held:
            print(held)
            print(host.execute("incus exec control -n -T -- journalctl -u space-nap -n 40 --no-pager -o short-precise 2>&1; incus exec edge -n -T -- journalctl -u caddy -n 30 --no-pager 2>&1")[1])
            diagnose("nap")
        assert "nap-page" in held, held
        assert nap_status() == "RUNNING", nap_status()

    with subtest("the Edge Space reaches only Sablier's port in the Control Space"):
        control_ip = host.succeed("incus list control -c 4 --format csv").split()[0]
        host.succeed(f"incus exec edge -n -T -- curl -s -m 5 -o /dev/null http://{control_ip}:10000/")
        host.fail(f"incus exec edge -n -T -- timeout 5 bash -c '</dev/tcp/{control_ip}/22'")
        host.fail(f"timeout -s KILL 30 incus exec web2 --project spaces -n -T -- curl -s -m 5 -o /dev/null http://{control_ip}:10000/")

    with subtest("delete removes the space's sleep unit"):
        space("delete nap")
        host.fail("incus exec control -n -T -- test -e /etc/systemd/system/space-nap.service")
        host.fail("incus exec control -n -T -- test -e /etc/systemd/system/sablier.service.d/space-nap.service.conf")
        assert unit_state("nap") == "inactive", unit_state("nap")

    def ip_of(name):
        return space_config(name)["expanded_devices"]["eth0"]["ipv4.address"]

    def status_of(name):
        return host.succeed(f"incus list {name} --project spaces -c s --format csv").strip()

    def reach(name, ip, port):
        return host.execute(f"timeout -s KILL 30 incus exec {name} --project spaces -n -T -- timeout 5 bash -c '</dev/tcp/{ip}/{port}'")[0] == 0

    def entered(name, prop):
        return int(host.succeed(f"incus exec control -n -T -- systemctl show -P {prop} space-{name}.service").strip() or 0)

    with subtest("a Shared Service Space is reachable only by its consumers on its port, wakes first and sleeps last"):
        host.succeed("printf 'none\\n' | incus exec control -- space create db --memory 512MiB --disk 2GiB --service-port 5000")
        host.wait_until_succeeds("timeout -s KILL 20 incus exec db --project spaces -n -T -- true", timeout=180)
        in_space(
            "db",
            "printf \"[Service]\\nExecStartPre=/bin/sleep 15\\nExecStart=python3 -m http.server 5000\\n"
            "[Install]\\nWantedBy=multi-user.target\\n\" > /etc/systemd/system/db.service"
            " && printf \"[Service]\\nExecStart=python3 -m http.server 6000\\n"
            "[Install]\\nWantedBy=multi-user.target\\n\" > /etc/systemd/system/other.service"
            " && systemctl daemon-reload && systemctl enable --no-block --now db other",
        )
        host.fail("printf 'none\\n' | incus exec control -- space create c0 --uses web2")
        db_ip = ip_of("db")
        for name in ("c1", "c2"):
            host.succeed(f"printf 'none\\n' | incus exec control -- space create {name} --memory 512MiB --disk 2GiB --uses db")
        try:
            for name in ("c1", "c2"):
                host.wait_until_succeeds(f"incus query /1.0/network-acls/space-isolation | grep -qF '\"{ip_of(name)}\"'", timeout=60)
                host.wait_until_succeeds(f"timeout -s KILL 40 incus exec {name} --project spaces -n -T -- timeout 5 bash -c '</dev/tcp/{db_ip}/5000'", timeout=180)
                assert not reach(name, db_ip, 6000), name
                assert not reach(name, db_ip, 22), name
            assert not reach("web2", db_ip, 5000)
            assert unit_state("db") == "active", unit_state("db")
            host.fail("incus exec control -n -T -- space delete db")

            space("stop c1")
            time.sleep(5)
            assert status_of("db") == "RUNNING" and unit_state("db") == "active", (status_of("db"), unit_state("db"))
            space("stop c2")
            host.wait_until_succeeds("incus list db --project spaces -c s --format csv | grep -qx STOPPED", timeout=180)
            assert unit_state("db") == "inactive", unit_state("db")

            space("start c1")
            host.wait_until_succeeds('test "$(incus exec control -n -T -- systemctl is-active space-c1.service || true)" = active', timeout=180)
            assert status_of("db") == "RUNNING", status_of("db")
            db_ready = entered("db", "ActiveEnterTimestampMonotonic")
            c1_started = entered("c1", "ActiveEnterTimestampMonotonic")
            assert 0 < db_ready <= c1_started, (db_ready, c1_started)
            host.wait_until_succeeds(f"timeout -s KILL 30 incus exec c1 --project spaces -n -T -- timeout 5 bash -c '</dev/tcp/{db_ip}/5000'", timeout=60)
        except Exception:
            diagnose("db")
            diagnose("c1")
            raise

    with subtest("deleting a consumer removes its network rule and lets its Shared Service Space sleep"):
        c2_ip = ip_of("c2")
        space("delete c2")
        host.wait_until_succeeds(f"! incus query /1.0/network-acls/space-isolation | grep -qF '\"{c2_ip}\"'", timeout=60)
        c1_ip = ip_of("c1")
        space("delete c1")
        host.wait_until_succeeds(f"! incus query /1.0/network-acls/space-isolation | grep -qF '\"{c1_ip}\"'", timeout=60)
        host.wait_until_succeeds("incus list db --project spaces -c s --format csv | grep -qx STOPPED", timeout=180)
        space("delete db")

    def gone(name):
        return name not in host.succeed("incus list --project spaces --format csv -c n").split()

    def leftovers(name, ip):
        volumes = json.loads(host.succeed("incus storage volume list default --project spaces --format json"))
        return [v["name"] for v in volumes if v["name"].split("/")[0] == name] + (
            ["acl"] if f'"{ip}"' in host.succeed("incus query /1.0/network-acls/space-isolation") else []
        )

    with subtest("an app container runs an OCI image with caps, the same network rules and clean deletion"):
        host.succeed("skopeo copy --insecure-policy --dest-tls-verify=false docker-archive:${appImage} docker://127.0.0.1:5000/test/web:1")
        image_count = len(json.loads(host.succeed("incus image list --project spaces --format json")))
        try:
            host.succeed("printf 'none\\n' | incus exec control -- space create app1 --kind app --image ${registry}/test/web:1 --cpu 1 --memory 256MiB --disk 1GiB --app-port 8080 --no-sleep")
        except Exception:
            print(host.execute("journalctl -u incus -n 60 --no-pager; incus image list")[1])
            raise
        app = space_config("app1")
        assert (app["config"].get("image.type"), app["config"]["user.space.kind"]) == ("oci", "app"), app["config"]
        assert (app["config"]["limits.cpu"], app["config"]["limits.memory"]) == ("1", "256MiB"), app["config"]
        assert app["expanded_devices"]["eth0"]["security.acls"] == "space-isolation", app["expanded_devices"]
        assert app["expanded_devices"]["root"]["size"] == "1GiB", app["expanded_devices"]
        app_ip = ip_of("app1")
        try:
            host.wait_until_succeeds(f"incus list app1 --project spaces -c 4 --format csv | grep -qF {app_ip}", timeout=120)
            assert in_space("app1", "cat /sys/fs/cgroup/memory.max").strip() == str(256 * 1024 * 1024)
            assert in_space("app1", "nproc").strip() == "1"
            rows = {line.split()[0]: line.split() for line in space("list").splitlines()[1:]}
            assert (rows["app1"][1], rows["web2"][1]) == ("app", "system"), rows
            app_preview = "demo-3--shop.previews.test.invalid"
            space("preview add app1 demo-3 shop --password app")
            client.wait_until_succeeds(f"curl -sk -m 10 --resolve {app_preview}:443:{host_ip} -u preview:app https://{app_preview}/ | grep -q app-page", timeout=180)
            host.wait_until_succeeds(f"incus exec edge -n -T -- curl -s -m 5 http://{app_ip}:8080/ | grep -q app-page", timeout=60)
            assert not reach("web2", app_ip, 8080)
        except Exception:
            diagnose("app1")
            raise
        fingerprint = app["config"]["volatile.base_image"]
        space("delete app1")
        assert gone("app1")
        host.wait_until_succeeds(f"! incus query /1.0/network-acls/space-isolation | grep -qF '\"{app_ip}\"'", timeout=60)
        assert leftovers("app1", app_ip) == [], leftovers("app1", app_ip)
        host.wait_until_succeeds(f"test $(incus image list --project spaces --format csv | wc -l) -eq {image_count}", timeout=240)
        pool_volumes = host.succeed("incus storage volume list default --all-projects --format csv -c n")
        assert fingerprint not in pool_volumes, pool_volumes

    with subtest("a Scratch Space skips the backup question, refuses Previews and sleep, takes a live Boost and copies from another space, and is deleted when its Lease runs out unless used"):
        host.succeed(
            "incus exec control -n -T -- sh -c 'mkdir -p /etc/systemd/system/scratch-expire.timer.d"
            " && printf \"[Timer]\\nOnActiveSec=10s\\nOnUnitActiveSec=\\nOnUnitActiveSec=10s\\n\" > /etc/systemd/system/scratch-expire.timer.d/test.conf"
            " && systemctl daemon-reload && systemctl restart scratch-expire.timer'"
        )
        client.succeed("systemd-run --unit internet ncat -lk 9000 --sh-exec 'echo internet'")
        client_ip = client.succeed("ip -4 -o addr show eth1 | awk '{print $4}' | cut -d/ -f1").strip()
        for bad in (
            "create bad--name --no-sleep",
            "create Tmp3 --scratch --note x",
            "create tmp3 --scratch",
            "create tmp3 --scratch --note x --lease 25h",
            "create tmp3 --scratch --note x --sleep",
            "create tmp3 --scratch --note x --app-port 80",
            "create tmp3 --note x",
        ):
            host.fail(f"incus exec control -n -T -- space {bad}")
        try:
            _, too_big = host.execute("incus exec control -n -T -- space create tmp3 --scratch --note x --memory 1GiB 2>&1")
            assert re.search(r"20\.0GiB disk.*5120MiB RAM left of their 5120MiB budget and the storage pool has [0-9.]+GiB disk free", too_big), too_big
            assert gone("tmp3")
            assert space("create tmp2 --scratch --disk 3GiB --lease 60s --note 'idle trial'").splitlines()[0] == "tmp2"
            tmp2 = space_config("tmp2")
            assert tmp2["ephemeral"], tmp2
            assert "limits.cpu" not in tmp2["config"], tmp2
            assert (tmp2["config"]["limits.cpu.allowance"], tmp2["config"]["limits.memory"]) == ("200ms/100ms", "4GiB"), tmp2
            tmp2_ip = ip_of("tmp2")
            out = space("create tmp1 --scratch --memory 512MiB --disk 2GiB --lease 60s --note 'thread 29'")
            created = time.time()
            assert out.splitlines() == ["tmp1", "Run commands: space exec tmp1 -- COMMAND", "Copy files in: space push tmp1 LOCAL_PATH SPACE_PATH"], out
            tmp1_ip = ip_of("tmp1")
            _, over = host.execute("incus exec control -n -T -- space create tmp3 --scratch --note x --memory 1GiB --disk 1GiB 2>&1")
            assert "512MiB RAM left of their 5120MiB budget" in over and "Ask for less" in over, over
            assert gone("tmp3")
            host.fail("incus exec control -n -T -- space set tmp1 --memory 2GiB")
            space("create tmp3 --scratch --note 'third fits' --memory 512MiB --disk 2GiB")
            space("stop tmp3")
            assert gone("tmp3")
            row = next(line for line in space("list").splitlines() if line.startswith("tmp1 "))
            assert re.search(r"\s[01]m\s+thread 29$", row), row
            host.fail("incus exec control -n -T -- test -e /etc/systemd/system/space-tmp1.service")
            host.fail("incus exec control -n -T -- space preview add tmp1 demo shop --password x")
            host.fail("incus exec control -n -T -- space staging add tmp1 demo shop --password x")
            host.fail("incus exec control -n -T -- space set tmp1 --sleep")
            host.fail("incus exec control -n -T -- space extend tmp1 --lease 25h")
            space("extend tmp1 --lease 24h")
            assert re.search(r"\s14[0-9]{2}m\s", next(line for line in space("list").splitlines() if line.startswith("tmp1 ")))
            space("extend tmp1 --lease 60s")
            space("push tmp1 /etc/hostname /root/pushed")
            assert space("exec tmp1 -- cat /root/pushed").strip() == "control"
            space(f"exec tmp1 -- timeout 5 bash -c '</dev/tcp/{client_ip}/9000'")
            space("exec tmp1 -- systemd-run --unit trial python3 -m http.server 7000")
            host.wait_until_succeeds(f"timeout 5 bash -c '</dev/tcp/{tmp1_ip}/7000'", timeout=30)
            space("start web2")
            host.wait_until_succeeds(f"timeout -s KILL 30 incus exec web2 --project spaces -n -T -- timeout 5 bash -c '</dev/tcp/{client_ip}/9000'", timeout=120)
            trial_pid = space("exec tmp1 -- systemctl show -P MainPID trial").strip()
            space("boost tmp1 --memory 1GiB --for 10m")
            host.fail("incus exec control -n -T -- space boost tmp1 --memory 64GiB --for 1m")
            space("boost tmp1 --memory 768MiB --cpu 3 --for 30s")
            boosted = space_config("tmp1")["config"]
            assert (boosted["limits.memory"], boosted["limits.cpu.allowance"]) == ("768MiB", "300ms/100ms"), boosted
            assert space("exec tmp1 -- cat /sys/fs/cgroup/memory.max").strip() == str(768 * 1024 * 1024)
            space("exec web2 -- sh -c 'mkdir -p /srv/build/lib && echo built > /srv/build/lib/out'")
            lease_before = space_config("tmp1")["config"]["user.space.lease-until"]
            time.sleep(2)
            assert "Copied" in space("contents copy web2:/srv/build tmp1:/opt")
            assert space("exec tmp1 -- cat /opt/build/lib/out").strip() == "built"
            assert space_config("tmp1")["config"]["user.space.lease-until"] > lease_before
            assert not reach("web2", tmp1_ip, 7000)
            while time.time() < created + 100:
                space("exec tmp1 -- true")
                time.sleep(10)
            assert not gone("tmp1")
            host.wait_until_succeeds("! incus config get tmp1 user.space.boost-until --project spaces | grep -q .", timeout=45)
            ended = space_config("tmp1")["config"]
            assert (ended["limits.memory"], ended["limits.cpu.allowance"], "user.space.boost-until" in ended) == ("512MiB", "200ms/100ms", False), ended
            assert space("exec tmp1 -- systemctl show -P MainPID trial").strip() == trial_pid
            host.wait_until_succeeds("! incus list --project spaces --format csv -c n | grep -qx tmp2", timeout=60)
            assert leftovers("tmp2", tmp2_ip) == [], leftovers("tmp2", tmp2_ip)
            space("stop tmp1")
            assert gone("tmp1") and leftovers("tmp1", tmp1_ip) == [], leftovers("tmp1", tmp1_ip)
        except Exception:
            print(host.execute("incus exec control -n -T -- journalctl -u scratch-expire --no-pager -n 50; incus exec control -n -T -- systemctl list-timers --all --no-pager")[1])
            raise

    def template_images():
        images = json.loads(host.succeed("incus image list --project spaces --format json"))
        return [i["fingerprint"] for i in images if any(a["name"] == "template/probe" for a in i["aliases"] or [])]

    def from_template(name):
        return space(f"create {name} --template probe --scratch --note templates --memory 512MiB --disk 3GiB")

    with subtest("a Template is built once, cached, rebuilt weekly and removed once unused"):
        host.succeed("incus file push ${probeTemplate} control/etc/space/templates/probe.sh")
        _, unknown = host.execute("incus exec control -n -T -- space create tpl1 --template nope --no-sleep 2>&1")
        assert "no Template named nope; available Templates: node, probe" in unknown, unknown
        _, app = host.execute("incus exec control -n -T -- space create tpl1 --kind app --image busybox --template probe --no-sleep 2>&1")
        assert "Templates are for system containers" in app, app
        assert gone("tpl1")
        try:
            first = from_template("tpl1")
            assert "Building Template probe" in first, first
            second = from_template("tpl2")
            assert "Building" not in second, second
            cached = template_images()
            assert len(cached) == 1, cached
            old_tool = in_space("tpl1", "template-tool").strip()
            assert old_tool.startswith("probe-") and in_space("tpl2", "template-tool").strip() == old_tool, old_tool
            assert space_config("tpl2")["config"]["user.space.template"] == "probe"
            assert "probe  cached " + cached[0][:12] in space("templates")
            host.succeed("incus exec control -n -T -- systemctl start template-refresh.service")
            rebuilt = template_images()
            assert len(rebuilt) == 1 and rebuilt != cached, (cached, rebuilt)
            assert cached[0] not in host.succeed("incus image list --all-projects --format csv -c f"), "old Template image kept"
            assert in_space("tpl1", "template-tool").strip() == old_tool
            from_template("tpl3")
            new_tool = in_space("tpl3", "template-tool").strip()
            assert new_tool.startswith("probe-") and new_tool != old_tool, (old_tool, new_tool)
            for name in ("tpl1", "tpl2", "tpl3"):
                space(f"stop {name}")
            assert not [n for n in host.succeed("incus list --project spaces --format csv -c n").split() if n.startswith(("tpl", "build--"))]
            host.succeed("incus project set spaces user.template.unused-after=1s")
            time.sleep(3)
            host.succeed("incus exec control -n -T -- systemctl start template-refresh.service")
            assert template_images() == [], template_images()
            assert "Removed Template probe" in host.succeed("incus exec control -n -T -- journalctl -u template-refresh --no-pager")
            host.succeed("incus project unset spaces user.template.unused-after")
        except Exception:
            print(host.execute("incus exec control -n -T -- journalctl -u template-refresh --no-pager -n 80; incus image list --all-projects; incus list --all-projects")[1])
            raise

    with subtest("Control Space cannot change the Host, the Control Space or the Personal Space"):
        host.fail("incus exec control -n -T -- incus config set core.https_address :9999")
        host.fail("incus exec control -n -T -- incus launch ubuntu/26.04 priv -c security.privileged=true")
        host.fail("incus exec control -n -T -- incus config device add web2 hostroot disk source=/ path=/mnt/host")
        _, hidden = host.execute("incus exec control -n -T -- incus list --project default --format csv -c n 2>&1")
        assert "control" not in hidden.split() and "personal" not in hidden.split(), hidden
        host.fail("incus exec control -n -T -- incus delete --force control")
        host.fail("incus exec control -n -T -- incus delete --force --project default personal")
        host.fail("incus exec control -n -T -- incus delete --force --project default edge")
        host.succeed("incus info control && incus info personal")

    def snapshots(name):
        return [s["name"] for s in json.loads(host.succeed(f"incus query '/1.0/instances/{name}/snapshots?recursion=1&project=spaces'"))]

    with subtest("the default policy takes nightly snapshots that expire"):
        config = space_config("web1")["config"]
        assert config["snapshots.schedule"] == "@daily" and config["snapshots.expiry"] == "7d", config
        host.succeed("incus config set web1 snapshots.schedule='* * * * *' snapshots.expiry=1M --project spaces")
        host.wait_until_succeeds("incus query '/1.0/instances/web1/snapshots?project=spaces' | grep -q nightly-", timeout=180)
        first = next(n for n in snapshots("web1") if n.startswith("nightly-"))
        host.wait_until_succeeds(f"! incus query '/1.0/instances/web1/snapshots?project=spaces' | grep -qF '/{first}?'", timeout=420)
        host.succeed("incus config set web1 snapshots.schedule=@daily snapshots.expiry=7d --project spaces")

    with subtest("the space command snapshots before it changes a space whose policy asks for it"):
        before = set(snapshots("web1"))
        space("set web1 --processes 400 --disk 3GiB")
        taken = set(snapshots("web1")) - before
        assert len(taken) == 1 and next(iter(taken)).startswith("before-set-"), taken
        web1 = space_config("web1")
        assert web1["config"]["limits.processes"] == "400", web1["config"]
        assert web1["expanded_devices"]["root"]["size"] == "3GiB", web1["expanded_devices"]

    with subtest("a space created with no snapshots gets none"):
        assert "snapshots.schedule" not in space_config("web2")["config"], space_config("web2")["config"]
        space("set web2 --processes 400")
        assert snapshots("web2") == [], snapshots("web2")

    with subtest("delete leaves no space, snapshot or storage volume behind"):
        host.succeed("incus snapshot create web1 s0 --project spaces")
        space("delete web1")
        names = [i["name"] for i in json.loads(host.succeed("incus list --project spaces --format json"))]
        assert "web1" not in names, names
        volumes = json.loads(host.succeed("incus storage volume list default --project spaces --format json"))
        assert not [v for v in volumes if v["name"].split("/")[0] == "web1"], volumes
        host.fail("test -e /var/lib/incus/storage-pools/default/containers-snapshots/spaces_web1")
        host.wait_until_succeeds(f"! incus query /1.0/network-acls/space-isolation | grep -qF '\"{web1_ip}\"'", timeout=60)
        client.wait_until_fails(f"curl -sk -m 10 --resolve demo-2--shop.previews.test.invalid:443:{host_ip} https://demo-2--shop.previews.test.invalid/", timeout=120)

    with subtest("a space created after a delete gets an address"):
        host.succeed("printf 'none\\n' | incus exec control -- space create late --memory 512MiB --disk 2GiB --no-sleep")
        status, _ = host.execute("timeout 120 sh -c 'until incus list late --project spaces -c 4 --format csv | grep -q 10.150.0.; do sleep 2; done'")
        if status != 0:
            diagnose("late")
        space("delete late")

    with subtest("both Personal Spaces are always on, take the Owner's key and have no Incus powers"):
        for name in ("personal", "personal-nixos"):
            personal = json.loads(host.succeed(f"incus query /1.0/instances/{name}"))
            assert personal["config"]["boot.autostart"] == "true" and personal["status"] == "Running", personal
            code = host.succeed(
                f"incus exec {name} -n -T -- curl -sk -o /dev/null -w '%{{http_code}}' https://10.150.0.1:8443/1.0/instances"
            )
            assert code == "403", (name, code)
            assert host.succeed(f"incus exec {name} -n -T -- cat /root/.ssh/authorized_keys").strip() == "${keys.snakeOilPublicKey}", name

    with subtest("the NixOS Personal Space runs NixOS with Nix and its own configuration"):
        assert host.succeed("incus exec personal-nixos -n -T -- nixos-version").startswith("26.05"), host.succeed("incus exec personal-nixos -n -T -- nixos-version")
        assert host.succeed("incus exec personal-nixos -n -T -- cat /proc/sys/kernel/hostname").strip() == "personal-nixos"
        host.succeed("incus exec personal-nixos -n -T -- nix --version")
        host.succeed("incus exec personal-nixos -n -T -- grep -q lxc-container.nix /etc/nixos/configuration.nix")
        host.succeed("incus exec personal-nixos -n -T -- test -f /etc/nixos/incus.nix")
        host.succeed("incus exec personal-nixos -n -T -- systemctl is-active -q sshd.service")
  '';
}
