{ pkgs, lib, ... }:

{
  imports = [
    ../../../home/modules/music/default.nix
    ./services/reverse-tunnel.nix
    ./services/opencode-remote.nix
    ./services/vaultwarden-backup.nix
    ../../../home/modules/notification-light/default.nix
  ];

  session.niri = {
    main-path = ./config.kdl;
  };
}
