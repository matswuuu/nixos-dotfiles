{
  imports = [
    ../core/boot.nix
    ../core/dbus.nix
    ../core/gc.nix
    ../core/i18n.nix
    ../core/nix.nix
    ../core/packages.nix
    ../core/state-version.nix
    ../core/users.nix

    ../hardware/bluetooth.nix
    ../hardware/tablet.nix
    ../hardware/uinput.nix

    ../services/blocky.nix
    ../services/openssh.nix
    ../services/polkit.nix
    ../services/security.nix
    ../services/syncthing.nix
    ../services/udisk.nix
    ../services/upower.nix

    ../programs/docker.nix
    ../programs/nix-ld.nix
    ../programs/fish/default.nix
    ../programs/matswuuu-vpn.nix
    ../programs/matswuuugram-desktop.nix
    ../programs/ssh.nix
  ];
}
