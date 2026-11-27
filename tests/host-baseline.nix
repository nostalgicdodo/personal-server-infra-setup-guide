{ hostBaseline }:
{ pkgs, ... }:
let
  keys = import "${pkgs.path}/nixos/tests/ssh-keys.nix" pkgs;
  ramMiB = 1024;
in
{
  name = "host-baseline";

  nodes.host =
    { config, lib, ... }:
    {
      imports = [ hostBaseline ];

      swapDevices = lib.mkVMOverride (import ../host/swap.nix { inherit config; }).swapDevices;

      server = {
        hostName = "host";
        domain = "test.invalid";
        timeZone = "Europe/Berlin";
        ownerUser = "owner";
        ownerPublicKeys = [ keys.snakeOilPublicKey ];
        inherit ramMiB;
        diskGiB = 4;
      };

      virtualisation.memorySize = ramMiB;
      virtualisation.diskSize = 4096;

      users.users.root.openssh.authorizedKeys.keys = [ keys.snakeOilPublicKey ];
      users.users.${config.server.ownerUser}.initialPassword = "correct-horse";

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
    host.wait_for_open_port(22)
    host.wait_for_unit("multi-user.target")
    client.wait_for_unit("multi-user.target")

    client.succeed(
        "install -m 600 ${keys.snakeOilPrivateKey} /root/id",
    )
    ssh = "ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o ConnectTimeout=10 "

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
  '';
}
