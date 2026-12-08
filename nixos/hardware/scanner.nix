{ pkgs, username, ... }:

{
  # SANE scanner support. The Canon CanoScan 5600F is handled by the
  # `genesys` backend that ships with the default sane-backends package,
  # so no extra/proprietary backend is needed. udev rules from sane-backends
  # grant the `scanner` and `lp` groups access to the USB device.
  hardware.sane.enable = true;

  users.users.${username}.extraGroups = [
    "scanner"
    "lp"
  ];

  environment.systemPackages = with pkgs; [
    simple-scan # GNOME Document Scanner GUI (works fine on niri/Wayland)
  ];
}
