{
  zramSwap.enable = true;
  boot.kernel.sysctl."vm.page-cluster" = 0;
  swapDevices = [
    {
      device = "/swapfile";
      size = 8192;
    }
  ];
}
