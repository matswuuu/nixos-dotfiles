{ config, ... }:

{
  # Reverse SSH tunnel to the VDS (see home/modules/reverse-tunnel). Modules
  # add their own `forwards`; after changing them, rebuild and run
  # `reverse-tunnel-setup` once to re-provision the VDS (user, sshd, Caddy).
  services.reverse-tunnel = {
    enable = true;
    hostFile = config.sops.secrets."vds/host".path;
    user = "tunnel";
    # ~/.ssh/config alias (home/modules/ssh), root + yoru key
    adminSshFile = config.sops.secrets."vds/admin_ssh".path;
    # PC sshd reachable on the VDS at 127.0.0.1:2222 (not public):
    #   ssh -J ru-1 -p 2222 matswuuu@127.0.0.1
    forwards.ssh = {
      localPort = 22;
      remotePort = 2222;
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
      public = true;
    };
  };
}
