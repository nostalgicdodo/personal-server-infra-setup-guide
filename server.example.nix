# Per-server values. Copy to server.nix (untracked) on the Host and fill in.
# Field meanings: the `server` options in host/baseline.nix.
{
  imports = [ ./hardware-configuration.nix ];

  boot.loader.grub.device = "/dev/sda";

  server = {
    hostName = "my-server";
    domain = "example.com";
    timeZone = "Etc/UTC";
    ownerUser = "owner";
    ownerPublicKeys = [ "ssh-ed25519 AAAA... owner@desktop" ];
    ramMiB = 32768;
    diskGiB = 400;
    scratchRamBudgetMiB = 16384;
  };
}
