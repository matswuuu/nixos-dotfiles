{ config, lib, ... }:

{
  programs.ssh = {
    enable = true;
    enableDefaultConfig = false;

    settings = {
      "github.com" = {
        hostname = "github.com";
        user = "git";
        identityFile = "~/.ssh/github";
      };

      "gitlab.com" = {
        hostname = "gitlab.com";
        user = "git";
        identityFile = "~/.ssh/gitlab";
      };

      "ru-1" = {
        hostname = "ru-1.matswuuu.dev";
        user = "root";
        port = 22;
        identityFile = "~/.ssh/yoru/ru-1";
      };

      "storage" = {
        hostname = "storage.dedi.c7x.dev";
        user = "matswuuu";
        port = 22;
        identityFile = "~/.ssh/cristalix";
      };

      "mokou" = {
        hostname = "mokou.dedi.c7x.dev";
        user = "matswuuu";
        port = 22;
        identityFile = "~/.ssh/cristalix";
      };

      "new2b2t" = {
        hostname = "new2b2t.dedi.c7x.dev";
        user = "matswuuu";
        port = 22;
        identityFile = "~/.ssh/cristalix";
      };
    };
  };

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
