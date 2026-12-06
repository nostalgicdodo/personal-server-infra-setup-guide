# Turns the NixOS Personal Space configuration into an Incus container image that writes that configuration into /etc/nixos on first boot.
{ pkgs, ... }:
{
  imports = [ ./configuration.nix ];

  installer.cloneConfig = false;

  virtualisation.lxc.templates.etc-hostname = {
    enable = true;
    target = "/etc/hostname";
    template = ../hostname.tpl;
    when = [
      "create"
      "copy"
    ];
  };

  virtualisation.lxc.templates.hostname = {
    enable = true;
    target = "/etc/nixos/incus.nix";
    template = pkgs.writeText "incus.nix.tpl" ''
      { networking.hostName = "{{ instance.name }}"; }
    '';
    when = [
      "create"
      "copy"
    ];
  };

  systemd.services.write-nixos-configuration = {
    wantedBy = [ "multi-user.target" ];
    unitConfig.ConditionPathExists = "!/etc/nixos/configuration.nix";
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      ExecStart = "${pkgs.coreutils}/bin/install -m 0644 -D ${./configuration.nix} /etc/nixos/configuration.nix";
    };
  };
}
