{ config, lib, ... }:
let
  cfg = config.server;
in
{
  options.server = {
    hostName = lib.mkOption {
      type = lib.types.strMatching "[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?";
      description = "Host name of this server.";
    };
    domain = lib.mkOption {
      type = lib.types.str;
      example = "example.com";
      description = "Domain that Previews and Staging Sites live under.";
    };
    timeZone = lib.mkOption {
      type = lib.types.str;
      example = "Asia/Kolkata";
      description = "Owner's time zone. Nightly upgrades and reboots follow it.";
    };
    adminUser = lib.mkOption {
      type = lib.types.str;
      default = "admin";
      description = "Name of the non-root admin user.";
    };
    adminPublicKeys = lib.mkOption {
      type = lib.types.nonEmptyListOf lib.types.str;
      description = "SSH public keys allowed to log in as the admin user.";
    };
    ramMiB = lib.mkOption {
      type = lib.types.ints.positive;
      description = "RAM of this server in MiB. The disk swap file is this size.";
    };
    diskGiB = lib.mkOption {
      type = lib.types.ints.positive;
      description = "Disk size of this server in GiB.";
    };
    flakePath = lib.mkOption {
      type = lib.types.str;
      default = "/etc/nixos/personal-server";
      description = "Where this repo is cloned on the Host. Nightly upgrades build from it.";
    };
  };

  config = {
    networking.hostName = cfg.hostName;
    networking.domain = cfg.domain;
    time.timeZone = cfg.timeZone;

    services.openssh = {
      enable = true;
      openFirewall = false;
      settings = {
        PasswordAuthentication = false;
        KbdInteractiveAuthentication = false;
        PermitRootLogin = "no";
        AuthenticationMethods = "publickey";
      };
    };

    networking.nftables.enable = true;
    networking.firewall = {
      enable = true;
      allowedTCPPorts = [
        22
        80
        443
      ];
      allowedUDPPorts = [ ];
    };

    users.users.${cfg.adminUser} = {
      isNormalUser = true;
      extraGroups = [ "wheel" ];
      openssh.authorizedKeys.keys = cfg.adminPublicKeys;
    };
    security.sudo.wheelNeedsPassword = false;

    zramSwap = {
      enable = true;
      memoryPercent = 25;
      priority = 100;
    };
    swapDevices = [
      {
        device = "/var/lib/swapfile";
        size = cfg.ramMiB;
        priority = 10;
      }
    ];

    system.autoUpgrade = {
      enable = true;
      flake = "path:${cfg.flakePath}#host";
      flags = [
        "--override-input"
        "nixpkgs"
        "https://channels.nixos.org/nixos-26.05/nixexprs.tar.xz"
        "--no-write-lock-file"
      ];
      dates = "04:00";
      randomizedDelaySec = "0";
      allowReboot = true;
      rebootWindow = {
        lower = "03:59";
        upper = "06:00";
      };
    };

    nix.settings.experimental-features = [
      "nix-command"
      "flakes"
    ];

    system.stateVersion = lib.mkDefault "26.05";
  };
}
