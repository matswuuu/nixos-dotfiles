{
  config,
  lib,
  pkgs,
  username,
  ...
}:
# slskd: Soulseek client, in Docker, used by Lidarr (Tubifarry plugin) and
# Explo through its API. Web UI and API on 127.0.0.1:5030 only.
#
# Behind CGNAT the Soulseek listen port can't be reached, so downloads only
# work from peers that accept incoming connections (most do).
#
# Shares library/ (read-only): many Soulseek users won't upload to peers that
# share nothing. Set shares.directories = [ ] to share nothing.
let
  cfg = config.services.music;
  ph = config.sops.placeholder;
  dl = "${cfg.downloadsDir}/slskd";

  settings = pkgs.writeText "slskd.yml" ''
    web:
      ip_address: 127.0.0.1
      port: ${toString cfg.ports.slskd}
    directories:
      downloads: ${dl}/complete
      incomplete: ${dl}/incomplete
    shares:
      directories:
        - ${cfg.libraryDir}/library
    retention:
      files:
        complete: ${toString (14 * 24 * 60)}
        incomplete: ${toString (24 * 60)}
  '';
in
{
  sops.secrets = {
    # A Soulseek account is created on the first login with a free username.
    "music/slskd/soulseek_username" = { };
    "music/slskd/soulseek_password" = { };
    "music/slskd/web_password" = { };
    "music/slskd/api_key" = { };
  };
  sops.templates."slskd.env".content = ''
    SLSKD_SLSK_USERNAME=${ph."music/slskd/soulseek_username"}
    SLSKD_SLSK_PASSWORD=${ph."music/slskd/soulseek_password"}
    SLSKD_USERNAME=${username}
    SLSKD_PASSWORD=${ph."music/slskd/web_password"}
    SLSKD_API_KEY=cidr=127.0.0.1/32,::1/128;${ph."music/slskd/api_key"}
  '';

  virtualisation.oci-containers.containers.slskd = {
    image = "slskd/slskd:latest";
    networks = [ "host" ];
    user = cfg.containerUser;
    volumes = [
      "${cfg.stateDir}/slskd:/app"
      "${settings}:/app/slskd.yml:ro"
      "${dl}:${dl}"
      "${cfg.libraryDir}/library:${cfg.libraryDir}/library:ro"
    ];
    environmentFiles = [ config.sops.templates."slskd.env".path ];
  };
}
