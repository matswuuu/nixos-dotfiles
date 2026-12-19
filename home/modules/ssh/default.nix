{ config, lib, ... }:

{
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
    };
  };

  sops.templates."ssh-hosts".content = ''
    Host ${config.sops.placeholder."ssh/hosts/ru-1"}
      IdentityFile ~/.ssh/yoru/ru-1.pub
      IdentitiesOnly yes

    Host ${config.sops.placeholder."ssh/hosts/nl-1"}
      IdentityFile ~/.ssh/yoru/nl-1.pub
      IdentitiesOnly yes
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
