{ hostBaseline }:
{ pkgs, ... }:
let
  keys = import "${pkgs.path}/nixos/tests/ssh-keys.nix" pkgs;
  ramMiB = 1024;
in
{
  name = "host-baseline";

  nodes.host =
    { modulesPath, ... }:
    {
      imports = [ hostBaseline ];

      server = {
        hostName = "host";
        domain = "test.invalid";
        timeZone = "Asia/Kolkata";
        adminUser = "owner";
        adminPublicKeys = [ keys.snakeOilPublicKey ];
        inherit ramMiB;
        diskGiB = 4;
      };

      virtualisation.memorySize = ramMiB;
      virtualisation.diskSize = 4096;

      users.users.root.openssh.authorizedKeys.keys = [ keys.snakeOilPublicKey ];
      users.users.owner.initialPassword = "correct-horse";

      environment.systemPackages = [ pkgs.socat ];
      system.autoUpgrade.enable = pkgs.lib.mkForce false;
    };

  nodes.client =
    { ... }:
    {
      environment.systemPackages = [
        pkgs.nmap
        pkgs.sshpass
      ];
    };

  testScript = ''
    import re

    start_all()
    host.wait_for_unit("sshd.service")
    host.wait_for_unit("multi-user.target")
    client.wait_for_unit("multi-user.target")

    client.succeed(
        "install -m 600 ${keys.snakeOilPrivateKey} /root/id",
    )
    ssh = "ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o ConnectTimeout=10 "

    with subtest("admin user logs in with a key"):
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
        for port in (80, 443, 8080, 5432):
            host.wait_for_open_port(port)
        scan = client.succeed("nmap -Pn -n -p- -T4 --max-retries 1 --min-rate 5000 -oG - host")
        open_ports = sorted(int(p) for p in re.findall(r"(\d+)/open/tcp", scan))
        assert open_ports == [22, 80, 443], f"open ports: {open_ports}\n{scan}"

    with subtest("swap is zram of 25% of RAM plus a file equal to RAM"):
        host.wait_until_succeeds("swapon --show --noheadings | grep -q zram")
        host.wait_until_succeeds("swapon --show --noheadings | grep -q /var/lib/swapfile")
        mem_total = int(host.succeed("awk '/MemTotal/ {print $2 * 1024}' /proc/meminfo"))
        sizes = {}
        for line in host.succeed("swapon --show=NAME,SIZE --bytes --noheadings").splitlines():
            name, size = line.split()
            sizes[name] = int(size)
        zram = next(v for k, v in sizes.items() if "zram" in k)
        swapfile = sizes["/var/lib/swapfile"]
        assert abs(zram - mem_total / 4) <= mem_total * 0.01, f"zram {zram}, RAM {mem_total}"
        assert abs(swapfile - ${toString ramMiB} * 1024 * 1024) <= 64 * 1024, f"swap file {swapfile}"
  '';
}
