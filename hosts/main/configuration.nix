{
  inputs,
  lib,
  config,
  pkgs,
  username,
  ...
}:
{
  imports = [
    ../../nixos/profiles/desktop-niri.nix
    ../../nixos/hardware/rgb-off.nix
    ../../nixos/hardware/scanner.nix
    ../../nixos/services/ollama/default.nix
    ../../nixos/services/music/default.nix
    #../../nixos/services/lact/default.nix
    ./game/steam.nix
    ./network/networking.nix
    ./packages.nix
    ./hardware/disk2.nix
    ./hardware/disk3.nix
    ./hardware/gpu.nix
    ./hardware/hardware-configuration.nix
    ./hardware/swap.nix
  ];

  users.users.${username}.openssh.authorizedKeys.keys = [
    "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAILq8tXTCqZ98d60BfC3sh/GX2VBopFX0AMKkkgsUSXUk"
  ];

  security.rtkit.enable = true;
}
