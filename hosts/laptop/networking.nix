{ config, username, ... }:
{
  users.users.${username}.extraGroups = [ "networkmanager" ];

  networking = {
    hostName = "laptop";
    networkmanager = {
      enable = true;
      wifi.powersave = false;
    };
    timeServers = [
      "0.pool.ntp.org"
      "1.pool.ntp.org"
    ];
  };
}
