{
  config,
  pkgs,
  username,
  ...
}:
# Downtify: follows artists on YouTube Music, and also checks Deezer and
# MusicBrainz for releases YouTube Music doesn't list. It downloads each
# artist's whole catalog (albums, EPs, singles) and then every new release,
# from YouTube Music, then YouTube, then SoundCloud.
# Web UI on 127.0.0.1:8020, in Docker.
#
# Follow artists in the web UI (Monitor → Artists). downtify-sync.service
# (daily, and after every start) also follows every artist folder in
# library/, and indexes library/ (read-only) so songs already there are
# linked, not downloaded again. New songs land in
# libraryDir/downtify/<Artist>/<Album>/, which Navidrome picks up.
#
# Sign in as admin; the sync sets a random password on its first run:
#   sudo cat /var/lib/music/downtify/admin_password
# Names with no single exact match on YouTube Music are skipped and logged
# (journalctl -u downtify-sync); follow those in the web UI: Monitor →
# Artists, type the name and pick the right one.
let
  cfg = config.services.music;
  port = cfg.ports.downtify;
  stateDir = "${cfg.stateDir}/downtify";
  downloadDir = "${cfg.libraryDir}/downtify";
  # Unfinished downloads, on the same disk as downloadDir so moving a
  # finished song in is instant and Navidrome never sees a partial file.
  workDir = "${cfg.downloadsDir}/downtify";
  library = "${cfg.libraryDir}/library";
in
{
  virtualisation.oci-containers.containers.downtify = {
    image = "ghcr.io/henriquesebastiao/downtify:3.16.1";
    networks = [ "host" ];
    user = cfg.containerUser;
    # The image's entrypoint.sh hard-codes --host 0.0.0.0; with host
    # networking that would put it on the LAN.
    entrypoint = "/sbin/tini";
    cmd = [
      "-g"
      "--"
      "python"
      "main.py"
      "web"
      "--host"
      "127.0.0.1"
    ];
    volumes = [
      "${stateDir}:/data"
      "${downloadDir}:${downloadDir}"
      "${workDir}:${workDir}"
      "${library}:${library}:ro"
    ];
    environment = {
      HOME = "/data";
      DOWNTIFY_PORT = toString port;
      DOWNLOAD_DIR = downloadDir;
      YTDLP_DIR = workDir;
      DOWNTIFY_DISCOVERY = "false";
      TZ = config.time.timeZone;
      # Daily checks at night rather than whenever the watch was added.
      DOWNTIFY_MONITOR_SYNC_TIME = "04:00";
    };
  };

  systemd.services.downtify-sync = {
    description = "Follow every library artist in Downtify";
    after = [ "docker-downtify.service" ];
    requires = [ "docker-downtify.service" ];
    # Also after every (re)start of the container.
    wantedBy = [ "docker-downtify.service" ];
    serviceConfig = {
      Type = "oneshot";
      User = username;
      Group = "music";
      ExecStart = "${pkgs.python3}/bin/python3 -I ${./downtify-sync.py} http://127.0.0.1:${toString port} ${library} ${stateDir}/admin_password";
    };
  };

  systemd.timers.downtify-sync = {
    wantedBy = [ "timers.target" ];
    timerConfig = {
      OnCalendar = "03:30";
      Persistent = true;
    };
  };
}
