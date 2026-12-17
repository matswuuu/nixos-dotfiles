{ pkgs, username, ... }:

{
  virtualisation.docker = {
    enable = true;
    enableOnBoot = true;
    extraPackages = [
      pkgs.docker-buildx
    ];
    daemon.settings = {
      dns = [
        "192.168.2.1"
      ];
    };
  };

  users.users.${username}.extraGroups = [ "docker" ];
}
