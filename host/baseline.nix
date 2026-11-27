{ config, lib, ... }:
let
  cfg = config.server;
in
{
  options.server = {
    hostName = lib.mkOption {
      type = lib.types.strMatching "[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?";
      description = "Host name of the Host.";
    };
    domain = lib.mkOption {
      type = lib.types.str;
      example = "example.com";
      description = "Domain that Previews and Staging Sites live under.";
    };
    timeZone = lib.mkOption {
      type = lib.types.str;
      example = "Europe/Berlin";
      description = "Owner's time zone. Nightly upgrades and reboots follow it.";
    };
    ownerUser = lib.mkOption {
      type = lib.types.str;
      default = "owner";
      description = "Name of the Owner's non-root login on the Host.";
    };
    ownerPublicKeys = lib.mkOption {
      type = lib.types.nonEmptyListOf lib.types.str;
      description = "SSH public keys allowed to log in as the Owner's user.";
    };
    ramMiB = lib.mkOption {
      type = lib.types.ints.positive;
      description = "RAM of the Host in MiB. The disk swap file is this size.";
    };
    diskGiB = lib.mkOption {
      type = lib.types.ints.positive;
      description = "Disk size of the Host in GiB. The Incus storage pool is sized from it.";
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
    };

    users.users.${cfg.ownerUser} = {
      isNormalUser = true;
      extraGroups = [ "wheel" ];
      openssh.authorizedKeys.keys = cfg.ownerPublicKeys;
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
        "--update-input"
        "nixpkgs"
      ];
      dates = "03:00";
      randomizedDelaySec = "0";
      allowReboot = false;
    };

    systemd.services.reboot-on-kernel-change = {
      description = "Reboot if the current system has a different kernel than the booted one";
      startAt = "04:00";
      serviceConfig.Type = "oneshot";
      script = ''
        booted="$(readlink /run/booted-system/{initrd,kernel,kernel-modules})"
        current="$(readlink /nix/var/nix/profiles/system/{initrd,kernel,kernel-modules})"
        if [ "$booted" != "$current" ]; then
          systemctl reboot
        fi
      '';
    };

    nix.settings.experimental-features = [
      "nix-command"
      "flakes"
    ];

    system.stateVersion = lib.mkDefault "26.05";
  };
}
