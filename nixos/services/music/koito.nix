{
  config,
  lib,
  pkgs,
  username,
  ...
}:
# Koito: listening stats (top artists/albums/tracks by day, week, month and
# year, heatmap, streaks, monthly/yearly "Rewind"), in Docker. Navidrome
# scrobbles to it, and it relays every listen to ListenBrainz.org, which builds
# the recommendations and keeps a second copy of the history (Koito can
# re-import a ListenBrainz export). Public through the reverse tunnel, behind
# its login.
let
  cfg = config.services.music;
  ph = config.sops.placeholder;

  # The relay is only enabled once the real ListenBrainz token is in
  # secrets.yaml (the old systemd module did this in a wrapper too).
  entrypoint = pkgs.writeScript "koito-entrypoint" ''
    #!/bin/sh
    if [ -n "''${LISTENBRAINZ_TOKEN:-}" ] && [ "$LISTENBRAINZ_TOKEN" != CHANGEME ]; then
      export KOITO_ENABLE_LBZ_RELAY=true
      export KOITO_LBZ_RELAY_URL=https://api.listenbrainz.org/1
      export KOITO_LBZ_RELAY_TOKEN="$LISTENBRAINZ_TOKEN"
    fi
    unset LISTENBRAINZ_TOKEN
    exec /app/app
  '';
in
{
  sops.secrets = {
    "music/koito/admin_password" = { };
    "music/listenbrainz/token" = { };
  };
  sops.templates."koito.env".content = ''
    KOITO_DEFAULT_PASSWORD=${ph."music/koito/admin_password"}
    LISTENBRAINZ_TOKEN=${ph."music/listenbrainz/token"}
  '';

  virtualisation.oci-containers.containers.koito = {
    image = "gabehf/koito:v0.3.2";
    networks = [ "host" ];
    user = cfg.containerUser;
    entrypoint = "/entrypoint.sh";
    volumes = [
      "${cfg.stateDir}/koito:/etc/koito"
      "${entrypoint}:/entrypoint.sh:ro"
    ];
    environmentFiles = [ config.sops.templates."koito.env".path ];
    environment = {
      KOITO_BIND_ADDR = "127.0.0.1";
      KOITO_LISTEN_PORT = toString cfg.ports.koito;
      # Only used when the database is created.
      KOITO_DEFAULT_USERNAME = username;
      # The stats domain is public: show nothing until logged in.
      KOITO_LOGIN_GATE = "true";
      # Day/week boundaries in local time, whatever the browser says.
      KOITO_FORCE_TZ = config.time.timeZone;
    };
  };
}
