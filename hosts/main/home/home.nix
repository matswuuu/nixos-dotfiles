{ pkgs, lib, ... }:

{
  imports = [
    ../../../home/modules/music/default.nix
  ];

  programs.music.client.enable = true;

  session.niri = {
    main-path = ./config.kdl;
  };

  # OpenCode via VDS (see home/modules/ai/opencode/remote.nix).
  # Before enabling: add `opencode/server/password` to secrets.yaml
  # (otherwise sops-nix activation fails). After rebuilding, run
  # `opencode-vds-setup` once to provision the VDS (user, sshd, Caddy).
  services.opencode-remote = {
    enable = true;
    domain = "opencode.matswuuu.dev";
    tunnel = {
      host = "ru-1.matswuuu.dev";
      user = "tunnel";
      adminSsh = "ru-1"; # ~/.ssh/config alias (home/modules/ssh), root + yoru key
    };
    # PC sshd reachable on the VDS at 127.0.0.1:2222 (jump through the VDS).
    shell.enable = true;
  };

  # Pulls ~/infra vaultwarden backups into the "vaultwarden-backup" Syncthing
  # folder (~/Backups/vaultwarden). Needs the vaultwarden-backup/* secrets in
  # secrets.yaml (see home/modules/vaultwarden-backup).
  services.vaultwarden-backup-pull.enable = true;

  services.notification-light = {
    enable = true;
    duration = 0.5;
    apps = {
      telegram = {
        r = 138;
        g = 173;
        b = 244;
      };
      vesktop = {
        r = 88;
        g = 101;
        b = 242;
      };
      discord = {
        r = 88;
        g = 101;
        b = 242;
      };
    };
  };
}
