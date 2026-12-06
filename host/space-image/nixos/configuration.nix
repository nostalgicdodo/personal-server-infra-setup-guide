# NixOS configuration of the NixOS Personal Space: the image is built from it, and it is /etc/nixos/configuration.nix inside the space.
{ lib, modulesPath, pkgs, ... }:
{
  imports = [
    "${modulesPath}/virtualisation/lxc-container.nix"
  ] ++ lib.optional (builtins.pathExists ./incus.nix) ./incus.nix;

  networking = {
    hostName = lib.mkDefault "";
    dhcpcd.enable = false;
    useDHCP = false;
    useHostResolvConf = false;
  };

  systemd.network = {
    enable = true;
    networks."50-eth0" = {
      matchConfig.Name = "eth0";
      networkConfig.DHCP = "ipv4";
      linkConfig.RequiredForOnline = "routable";
    };
  };

  services.openssh.startWhenNeeded = false;

  nix.settings.experimental-features = [ "nix-command" "flakes" ];

  environment.systemPackages = with pkgs; [
    curl
    git
    jq
    vim
  ];

  system.stateVersion = "26.05";
}
