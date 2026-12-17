{ config, pkgs, username, ... }:
{
  users.users.${username}.extraGroups = [ "networkmanager" ];

  boot = {
    kernelParams = [
      "pcie_aspm=off"
      "rtw89_8852ce"
    ];
    extraModprobeConfig = ''
      options rtw89_core disable_ps_mode=Y
      options rtw89_pci disable_aspm_l1ss=Y disable_aspm_l1=Y disable_clkreq=Y
    '';
  };
  hardware = {
    enableRedistributableFirmware = true;
  };
  networking = {
    hostName = "main";
    networkmanager = {
      enable = true;
      wifi.powersave = false;
      dispatcherScripts = [
        {
          source = pkgs.writeScript "30-disable-wifi-powersave" ''
            #!/bin/sh
            export PATH=${pkgs.iw}/bin:$PATH
            case "$2" in
              up|vpn-up|connectivity-change)
                iw dev "$1" set power_save off 2>/dev/null || true
                ;;
            esac
          '';
        }
      ];
    };
    timeServers = [
      "0.pool.ntp.org"
      "1.pool.ntp.org"
    ];
    firewall = {
      enable = true;
      allowedTCPPorts = [
        7878
        8081
        8080
        8085
        8096
        8686
        8989

4096 4097        9117
        9696
      ];
      # ~/n8n anime-shorts worker (docker bridge br-anime) -> host Ollama
      interfaces."br-anime".allowedTCPPorts = [ 11434 ];
    };
  };
}
