{ config, lib, ... }:

{
  # Private keys live in Bitwarden (its SSH agent is SSH_AUTH_SOCK, see
  # nixos/programs/ssh.nix). identityFile points at the *public* key so ssh
  # asks the agent for that exact key; identitiesOnly stops it offering others.
  programs.ssh = {
    enable = true;
    enableDefaultConfig = false;

    includes = [ config.sops.templates."ssh-hosts".path ];

    settings = {
      "github.com" = {
        hostname = "github.com";
        user = "git";
        identityFile = "~/.ssh/github.pub";
        identitiesOnly = true;
      };

      "gitlab.com" = {
        hostname = "gitlab.com";
        user = "git";
        identityFile = "~/.ssh/gitlab.pub";
        identitiesOnly = true;
      };

      "ru-1" = {
        user = "root";
        port = 22;
        identityFile = "~/.ssh/yoru/ru-1.pub";
        identitiesOnly = true;
      };
    };
  };

  sops.templates."ssh-hosts".content = ''
    Host ru-1
      HostName ${config.sops.placeholder."vds/host"}
  '';

  home.file.".ssh/config".enable = false;

  home.activation.sshConfig = lib.hm.dag.entryAfter [ "linkGeneration" ] ''
    run mkdir -p "$HOME/.ssh"
    run chmod 700 "$HOME/.ssh"
    run rm -f "$HOME/.ssh/config"
    run install -m 600 ${
      lib.escapeShellArg (toString config.home.file.".ssh/config".source)
    } "$HOME/.ssh/config"
  '';
}
