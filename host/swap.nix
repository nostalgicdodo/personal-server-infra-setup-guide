{ config, ... }:
{
  zramSwap = {
    enable = true;
    memoryPercent = 25;
    priority = 100;
  };
  swapDevices = [
    {
      device = "/var/lib/swapfile";
      size = config.server.ramMiB;
      priority = 10;
    }
  ];
}
