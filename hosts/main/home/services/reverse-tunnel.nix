{ config, ... }:

{
  # Reverse SSH tunnel to ru-1 (see home/modules/reverse-tunnel). The ru-1
  # side is managed by ~/infra (ansible group_vars/reverse_tunnel/main.yml):
  # keep its forward list in sync with the forwards here and in other
  # modules (e.g. opencode on 4096, expose = "caddy").
  services.reverse-tunnel = {
    enable = true;
    hostFile = config.sops.secrets."vds/host".path;
    user = "tunnel";
    # ru-1's sshd after the Ansible bootstrap (terraform ssh_port).
    sshPort = 2222;
    # PC sshd reachable on ru-1 at 127.0.0.1:2022 (not public; 2222 is ru-1's own sshd):
    #   ssh -J ru-1 -p 2022 matswuuu@127.0.0.1
    forwards.ssh = {
      localPort = 22;
      remotePort = 2022;
    };
    # Syncthing sync protocol (nixos/services/syncthing.nix) is publicly
    # reachable at tcp://<vds>:22000, so peers can connect directly despite
    # CGNAT instead of falling back to relays. It's TLS with device-ID
    # pinning, so exposing it is fine; TCP only (QUIC/UDP can't go over ssh).
    # On each peer, set this device's address to
    #   tcp://<vds>:22000, dynamic
    forwards.syncthing = {
      localPort = 22000;
      remotePort = 22000;
      expose = "public";
    };
    forwards.navidrome = {
      localPort = 4533;
      remotePort = 4533;
      expose = "caddy";
    };
    forwards.koito = {
      localPort = 4110;
      remotePort = 4110;
      expose = "caddy";
    };
  };
}
