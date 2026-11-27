{ config, lib, pkgs, ... }:
let
  cfg = config.server;
  bridgeAddress = "10.150.0.1";
  roomImage = {
    alias = "ubuntu/26.04";
    metadata = pkgs.runCommand "ubuntu-26.04-incus-metadata.tar.xz" { } ''
      mkdir -p templates
      cp ${./room-image/metadata.yaml} metadata.yaml
      cp ${./room-image}/*.tpl templates/
      tar --sort=name --owner=0 --group=0 --mtime=@0 -cJf $out metadata.yaml templates
    '';
    rootfs = pkgs.fetchurl {
      url = "https://cloud-images.ubuntu.com/releases/resolute/release-20261108/ubuntu-26.04-server-cloudimg-amd64.squashfs";
      sha256 = "425579d4ce83fefc30458573f30fe21dba3f96a28b9602cbd7224002554303a0";
    };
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
      ROOM_IMAGE_ALIAS = roomImage.alias;
      ROOM_IMAGE_METADATA = roomImage.metadata;
      ROOM_IMAGE_ROOTFS = roomImage.rootfs;
      INCUS_CLIENT = "${pkgs.incus.client}/bin/incus";
      ROOM_COMMAND = "${../control-room/room}";
      INCUS_LISTEN = "${bridgeAddress}:8443";
    };
    text = builtins.readFile ../bootstrap/bootstrap.sh;
  };
  roomSync = pkgs.writers.writePython3Bin "room-sync" {
    flakeIgnore = [ "E501" ];
  } (builtins.readFile ./room-sync/room_sync.py);
in
{
  options.server.poolGiB = lib.mkOption {
    type = lib.types.ints.positive;
    default = cfg.diskGiB * 3 / 4;
    defaultText = lib.literalExpression "config.server.diskGiB * 3 / 4";
    description = "Size of the Incus btrfs storage pool file that holds all Server Room data.";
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
              "ipv6.address" = "none";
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
            };
            root = {
              path = "/";
              pool = "default";
              type = "disk";
            };
          };
        }) [ "default" "rooms" ];
        projects = [
          {
            name = "rooms";
            description = "App Server Rooms, managed from the Control Room";
            config = {
              "features.images" = "false";
              "features.profiles" = "true";
              "features.storage.volumes" = "true";
              "restricted" = "true";
              "restricted.containers.nesting" = "allow";
            };
          }
        ];
      };
    };

    networking.dhcpcd.denyInterfaces = [
      "veth*"
      "incusbr*"
    ];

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

    environment.systemPackages = [ bootstrap ];

    systemd.services.room-sync = {
      description = "Apply Server Room settings requested from the Control Room";
      after = [ "incus-preseed.service" ];
      requires = [ "incus.service" ];
      wantedBy = [ "multi-user.target" ];
      path = [ config.virtualisation.incus.package ];
      serviceConfig = {
        ExecStart = "${roomSync}/bin/room-sync";
        Restart = "always";
        RestartSec = 5;
      };
    };
  };
}
