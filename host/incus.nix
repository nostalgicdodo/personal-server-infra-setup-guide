{ config, lib, pkgs, ... }:
let
  cfg = config.server;
  bridgeAddress = "10.150.0.1";
  edgeAddress = "10.150.0.2";
  controlAddress = "10.150.0.3";
  sablierPort = "10000";
  sablier = pkgs.callPackage ./auto-sleep/sablier.nix { };
  caddyWithSablier = pkgs.caddy.withPlugins {
    plugins = [ "github.com/sablierapp/sablier-caddy-plugin@v1.0.2" ];
    hash = "sha256-fFSNfR+aWBfjsLv7KxFQc72GbXTJZOQpsOt/fK/yENg=";
  };
  caddy = caddyWithSablier.overrideAttrs (old: {
    doCheck = false;
    env = (old.env or { }) // {
      CGO_ENABLED = "0";
    };
  });
  npmBinary =
    name: version: hash: path:
    let
      tarball = pkgs.fetchurl {
        url = "https://registry.npmjs.org/${name}/-/${baseNameOf name}-${version}.tgz";
        inherit hash;
      };
    in
    pkgs.runCommand "${baseNameOf name}-${version}" { } ''
      tar -xzf ${tarball} -O ${path} > $out
      chmod 0755 $out
    '';
  opencode =
    let
      tarball = pkgs.fetchurl {
        url = "https://github.com/anomalyco/opencode/releases/download/v2.2.3/opencode-linux-x64.tar.gz";
        hash = "sha256-7zrur1UisQ1po9p7vW5tjSWfhFgz2WuDEHZ9NAexijU=";
      };
    in
    pkgs.runCommand "opencode-2.2.3" { } ''
      tar -xzf ${tarball} -O opencode > $out
      chmod 0755 $out
    '';
  claudeCode = npmBinary "@anthropic-ai/claude-code-linux-x64" "2.1.332" "sha256-HIny8eC+6TdCz/jekYH8B8cCzgZR8Ukrs7l0h9OoSvE=" "package/claude";
  spaceImage = {
    alias = "ubuntu/26.04";
    metadata = pkgs.runCommand "ubuntu-26.04-incus-metadata.tar.xz" { } ''
      mkdir -p templates
      cp ${./space-image/metadata.yaml} metadata.yaml
      cp ${./space-image}/*.tpl templates/
      tar --sort=name --owner=0 --group=0 --mtime=@0 -cJf $out metadata.yaml templates
    '';
    rootfs = pkgs.fetchurl {
      url = "https://cloud-images.ubuntu.com/releases/resolute/release-20261108/ubuntu-26.04-server-cloudimg-amd64.squashfs";
      sha256 = "425579d4ce83fefc30458573f30fe21dba3f96a28b9602cbd7224002554303a0";
    };
  };
  nixosSpaceImage =
    let
      build =
        (import "${pkgs.path}/nixos/lib/eval-config.nix" {
          inherit (pkgs.stdenv.hostPlatform) system;
          modules = [ ./space-image/nixos/image.nix ];
        }).config.system.build;
    in
    {
      alias = "nixos/26.05";
      metadata = pkgs.runCommand "nixos-26.05-incus-metadata.tar.xz" { } ''
        cp ${build.metadata}/tarball/*.tar.xz $out
      '';
      rootfs = "${build.squashfs}/nixos-lxc-image-${pkgs.stdenv.hostPlatform.system}.squashfs";
    };
  bootstrap = pkgs.writeShellApplication {
    name = "server-bootstrap";
    runtimeInputs = [
      config.virtualisation.incus.package
      pkgs.jq
      pkgs.coreutils
      pkgs.openssl
    ];
    runtimeEnv = {
      SPACE_IMAGE_ALIAS = spaceImage.alias;
      SPACE_IMAGE_METADATA = spaceImage.metadata;
      SPACE_IMAGE_ROOTFS = spaceImage.rootfs;
      NIXOS_IMAGE_ALIAS = nixosSpaceImage.alias;
      NIXOS_IMAGE_METADATA = nixosSpaceImage.metadata;
      NIXOS_IMAGE_ROOTFS = nixosSpaceImage.rootfs;
      INCUS_CLIENT = "${pkgs.incus.client}/bin/incus";
      SPACE_COMMAND = "${../control-space/space}";
      SCRATCH_EXPIRE_SERVICE = "${../control-space/scratch-expire.service}";
      SCRATCH_EXPIRE_TIMER = "${../control-space/scratch-expire.timer}";
      TEMPLATE_REFRESH_SERVICE = "${../control-space/template-refresh.service}";
      TEMPLATE_REFRESH_TIMER = "${../control-space/template-refresh.timer}";
      SPACE_TEMPLATES = "${../control-space/templates}";
      INCUS_LISTEN = "${bridgeAddress}:8443";
      CADDY = "${caddy}/bin/caddy";
      CADDY_UNIT = "${./edge/caddy.service}";
      EDGE_ADDRESS = edgeAddress;
      CONTROL_ADDRESS = controlAddress;
      SABLIER = "${sablier}/bin/sablier";
      SABLIER_UNIT = "${./auto-sleep/sablier.service}";
      OPENCODE = "${opencode}";
      CLAUDE_CODE = "${claudeCode}";
      OPENCODE_UNIT = "${./agents/opencode.service}";
      AGENT_GUIDE = "${../control-space/agent-guide.md}";
      DOMAIN = cfg.domain;
      OWNER_KEYS = pkgs.writeText "owner-keys" (lib.concatLines config.server.ownerPublicKeys);
    };
    text = builtins.readFile ../bootstrap/bootstrap.sh;
  };
  edgeSync = pkgs.writeShellApplication {
    name = "edge-sync";
    runtimeInputs = [
      config.virtualisation.incus.package
      pkgs.jq
      pkgs.coreutils
      pkgs.diffutils
    ];
    runtimeEnv = {
      HOST_ADDRESS = bridgeAddress;
      EDGE_ADDRESS = edgeAddress;
      CONTROL_ADDRESS = controlAddress;
      SABLIER_PORT = sablierPort;
      DOMAIN = cfg.domain;
      CADDY_GLOBAL = lib.optionalString (cfg.previewCertificates == "internal") "local_certs";
    };
    text = builtins.readFile ./edge/edge-sync.sh;
  };
in
{
  options.server.previewCertificates = lib.mkOption {
    type = lib.types.enum [
      "acme"
      "internal"
    ];
    default = "acme";
    description = "Where Preview certificates come from: Let's Encrypt (acme) or Caddy's own certificate authority (internal, for tests).";
  };

  options.server.poolGiB = lib.mkOption {
    type = lib.types.ints.positive;
    default = cfg.diskGiB * 3 / 4;
    defaultText = lib.literalExpression "config.server.diskGiB * 3 / 4";
    description = "Size of the Incus btrfs storage pool file that holds all Virtual Space data.";
  };

  options.server.scratchRamBudgetMiB = lib.mkOption {
    type = lib.types.ints.positive;
    default = cfg.ramMiB / 2;
    defaultText = lib.literalExpression "config.server.ramMiB / 2";
    description = "RAM that all Scratch Spaces together may reserve. Creating one that would pass it is refused.";
  };

  config = {
    virtualisation.incus = {
      enable = true;
      preseed = {
        networks = [
          {
            name = "incusbr0";
            type = "bridge";
            config = {
              "ipv4.address" = "${bridgeAddress}/24";
              "ipv4.nat" = "true";
              "ipv4.dhcp.ranges" = "10.150.0.10-10.150.0.99";
              "ipv6.address" = "none";
              "security.acls" = "space-isolation";
              "security.acls.default.ingress.action" = "drop";
              "security.acls.default.egress.action" = "allow";
            };
          }
        ];
        storage_pools = [
          {
            name = "default";
            driver = "btrfs";
            config.size = "${toString cfg.poolGiB}GiB";
          }
        ];
        profiles = map (project: {
          name = "default";
          inherit project;
          devices = {
            eth0 = {
              name = "eth0";
              network = "incusbr0";
              type = "nic";
              "security.acls" = "space-isolation";
              "security.acls.default.ingress.action" = "drop";
              "security.acls.default.egress.action" = "allow";
            };
            root = {
              path = "/";
              pool = "default";
              type = "disk";
            };
          };
        }) [ "default" "spaces" ];
        projects = [
          {
            name = "spaces";
            description = "App Virtual Spaces, managed from the Control Space";
            config = {
              "features.images" = "true";
              "features.profiles" = "true";
              "features.storage.volumes" = "true";
              "restricted" = "true";
              "restricted.containers.nesting" = "allow";
              "restricted.snapshots" = "allow";
              "user.scratch.ram-budget-mib" = toString cfg.scratchRamBudgetMiB;
            };
          }
        ];
      };
    };

    networking.dhcpcd.denyInterfaces = [
      "veth*"
      "incusbr*"
    ];

    networking.firewall.filterForward = true;
    networking.firewall.extraForwardRules = ''
      iifname "incusbr0" accept
      ip daddr ${edgeAddress} tcp dport { 80, 443 } ct status dnat accept
    '';

    networking.nftables.tables.space-dhcp = {
      family = "bridge";
      content = ''
        chain prerouting {
          type filter hook prerouting priority -350; policy accept;
          meta ibrname "incusbr0" ether type ip udp sport 68 udp dport 67 notrack
        }
      '';
    };

    networking.firewall.interfaces.incusbr0 = {
      allowedTCPPorts = [
        53
        8443
      ];
      allowedUDPPorts = [
        53
        67
      ];
    };

    environment.systemPackages = [
      bootstrap
      edgeSync
    ];

    systemd.services.space-isolation-acl = {
      description = "Create the space-isolation network ACL before Incus applies its preseed";
      after = [ "incus.service" ];
      requires = [ "incus.service" ];
      before = [ "incus-preseed.service" ];
      requiredBy = [ "incus-preseed.service" ];
      path = [ config.virtualisation.incus.package ];
      script = "incus network acl show space-isolation >/dev/null 2>&1 || incus network acl create space-isolation";
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
      };
    };

    systemd.services.edge-sync = {
      description = "Render Preview routes and space network rules from Virtual Space metadata";
      after = [ "incus.service" ];
      serviceConfig = {
        Type = "oneshot";
        ExecStart = "${edgeSync}/bin/edge-sync";
      };
    };

    systemd.timers.edge-sync = {
      wantedBy = [ "timers.target" ];
      timerConfig = {
        OnBootSec = "1min";
        OnUnitActiveSec = "15s";
        AccuracySec = "1s";
      };
    };
  };
}
