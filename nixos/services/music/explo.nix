{
  config,
  lib,
  pkgs,
  username,
  ...
}:
# Explo: "Discover Weekly" from ListenBrainz, in Docker. Every Tuesday it
# fetches your Weekly Exploration (made on Monday from your listens), downloads
# the tracks you don't have into explo/ (slskd first, then YouTube) and makes a
# "Weekly Exploration" playlist in Navidrome. Last week's downloads are deleted
# first. To keep an artist you like, follow it in Downtify (Monitor → Artists).
#
# Run it now: systemctl start docker-explo
let
  cfg = config.services.music;
  ph = config.sops.placeholder;
  stateDir = "${cfg.stateDir}/explo";
  python = pkgs.python3.withPackages (ps: [ ps.ytmusicapi ]);

  # There is no upstream image, so build one from the Nix package.
  exploImage = pkgs.dockerTools.buildLayeredImage {
    name = "explo";
    tag = "latest";
    contents = [
      pkgs.explo
      python
      pkgs.yt-dlp
      pkgs.ffmpeg
      pkgs.bash
      pkgs.coreutils
    ];
    config = {
      Entrypoint = [ (lib.getExe pkgs.explo) ];
      WorkingDir = "${pkgs.explo}/share/explo";
      Env = [
        "HOME=${stateDir}"
        "PATH=${
          lib.makeBinPath [
            python
            pkgs.yt-dlp
            pkgs.ffmpeg
            pkgs.bash
            pkgs.coreutils
          ]
        }"
      ];
    };
  };
in
{
  sops.secrets = {
    "music/listenbrainz/username" = { };
    "music/listenbrainz/token" = { };
    "music/navidrome/password" = { };
    "music/slskd/api_key" = { };
  };
  # Explo picks the parser from the file extension, so the name must end in .env.
  sops.templates."explo.env" = {
    # Read by the container's uid, not by root.
    mode = "0444";
    content = ''
      LISTENBRAINZ_USER=${ph."music/listenbrainz/username"}
      LISTENBRAINZ_USER_TOKEN=${ph."music/listenbrainz/token"}
      EXPLO_SYSTEM=subsonic
      SYSTEM_URL=http://127.0.0.1:${toString cfg.ports.navidrome}
      SYSTEM_USERNAME=${username}
      SYSTEM_PASSWORD=${ph."music/navidrome/password"}
      DOWNLOAD_DIR=${cfg.libraryDir}/explo/
      USE_SUBDIRECTORY=true
      DOWNLOAD_SERVICES=slskd,youtube
      SLSKD_URL=http://127.0.0.1:${toString cfg.ports.slskd}
      SLSKD_API_KEY=${ph."music/slskd/api_key"}
      SLSKD_DIR=${cfg.downloadsDir}/slskd/complete/
      SLSKD_MIGRATE_DOWNLOADS=true
      WEB_DATA_PATH=${stateDir}/config/
    '';
  };

  virtualisation.oci-containers.containers.explo = {
    image = "explo:latest";
    imageFile = exploImage;
    # Only the timer starts it.
    autoStart = false;
    autoRemoveOnStop = true;
    networks = [ "host" ];
    user = cfg.containerUser;
    volumes = [
      "${cfg.libraryDir}:${cfg.libraryDir}"
      "${cfg.downloadsDir}:${cfg.downloadsDir}"
      "${stateDir}:${stateDir}"
      "${config.sops.templates."explo.env".path}:/run/secrets/explo.env:ro"
    ];
    cmd = [
      "--config"
      "/run/secrets/explo.env"
      "--playlist=weekly-exploration"
      "--clean-downloads"
    ];
  };

  # One-shot: don't let systemd restart a failed run in a loop.
  systemd.services."docker-explo".serviceConfig.Restart = lib.mkForce "no";

  systemd.timers.explo = {
    wantedBy = [ "timers.target" ];
    timerConfig = {
      Unit = "docker-explo.service";
      OnCalendar = "Tue *-*-* 03:00:00";
      # Catch up at the next boot if the PC was off.
      Persistent = true;
      RandomizedDelaySec = "30m";
    };
  };
}
