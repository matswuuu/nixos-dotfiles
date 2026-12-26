{
  config,
  lib,
  pkgs,
  username,
  ...
}:
# Self-hosted music stack, running in Docker. Runs on this PC; phones and the
# laptop reach it through the reverse tunnel (hosts/main/home/services/
# reverse-tunnel.nix, Caddy on ru-1 from ~/infra).
#
#   Lidarr ── new releases of monitored artists ──┐  (slskd, YouTube fallback:
#   Explo  ── ListenBrainz "Weekly Exploration" ──┤   Tubifarry plugin / Explo)
#   Blissful ── missing tracks of Lidarr albums ──┤  (yt-dlp, on demand)
#                                                 ▼
#   libraryDir ─▶ Navidrome :4533 ──scrobble──▶ Koito :4110 ──relay──▶ ListenBrainz.org
#                 Subsonic + Jellyfin API       stats, Rewind          recommendations
#
# libraryDir layout (group "music", setgid, so every writer can manage files):
#   library/     Lidarr's root folder, and anything added by hand
#   explo/       Explo's Weekly Exploration, replaced every week
#   _playlists/  smart playlists from ./playlists (written on Navidrome start)
#
# The containers use host networking, so every service keeps its 127.0.0.1
# URL, and run as containerUser (<you>:music) so they own the shared
# directories. stateDir holds their config and databases; it starts empty -
# the old native data under /var/lib is deliberately not migrated.
#
# Secrets: `music/*` in secrets.yaml. music/listenbrainz/{username,token}
# start as CHANGEME; until they're set, Explo fails and Koito doesn't relay.
#
# First start (these settings live in the apps' own databases):
#   1. Navidrome (http://127.0.0.1:4533): create the admin with your username
#      and the password from music/navidrome/password (Explo logs in with it).
#   2. Koito (http://127.0.0.1:4110, your username, music/koito/admin_password):
#      Settings → API Keys, copy the key. In Navidrome, Personal →
#      "Scrobble to ListenBrainz", paste it (the BaseURL points to Koito).
#   3. Navidrome Plugins: enable listenbrainz-daily-playlist, set your
#      ListenBrainz username and the playlists (daily-jams, weekly-jams).
#   4. Lidarr (http://127.0.0.1:8686): System → Plugins → install Tubifarry,
#      add slskd (http://127.0.0.1:5030, key music/slskd/api_key) as indexer
#      and download client, YouTube as a lower-priority download client, and
#      libraryDir/library as the root folder.
#   5. Blissful (http://127.0.0.1:7373), Lidarr tab: http://127.0.0.1:8686 and
#      Lidarr's API key. Grabs single missing tracks/albums via yt-dlp.
#
#   sops decrypt --extract '["music"]["navidrome"]["password"]' secrets.yaml
let
  cfg = config.services.music;

  # Every shared directory, with the ownership it needs. The same list feeds
  # tmpfiles (at boot) and music-dirs.service (before any music service
  # starts), so the two can't drift apart.
  dirs = [
    {
      path = cfg.libraryDir;
      mode = "2775";
      user = username;
      group = "music";
    }
    {
      path = "${cfg.libraryDir}/library";
      mode = "2775";
      user = username;
      group = "music";
    }
    {
      path = "${cfg.libraryDir}/explo";
      mode = "2775";
      user = username;
      group = "music";
    }
    {
      # Mirrored from ./playlists by navidrome-playlists.service.
      path = "${cfg.libraryDir}/_playlists";
      mode = "0755";
      user = username;
      group = "music";
    }
    {
      path = cfg.downloadsDir;
      mode = "2775";
      user = username;
      group = "music";
    }
    {
      path = "${cfg.downloadsDir}/slskd";
      mode = "2775";
      user = username;
      group = "music";
    }
    {
      path = "${cfg.downloadsDir}/slskd/complete";
      mode = "2775";
      user = username;
      group = "music";
    }
    {
      path = "${cfg.downloadsDir}/slskd/incomplete";
      mode = "2775";
      user = username;
      group = "music";
    }
    {
      path = "${cfg.downloadsDir}/blissful";
      mode = "2775";
      user = username;
      group = "music";
    }
    {
      path = cfg.backupDir;
      mode = "0755";
      user = "root";
      group = "root";
    }
    {
      path = "${cfg.backupDir}/navidrome";
      mode = "0700";
      user = username;
      group = "music";
    }
    {
      path = cfg.stateDir;
      mode = "0755";
      user = username;
      group = "music";
    }
    {
      path = "${cfg.stateDir}/navidrome";
      mode = "0755";
      user = username;
      group = "music";
    }
    {
      path = "${cfg.stateDir}/koito";
      mode = "0750";
      user = username;
      group = "music";
    }
    {
      path = "${cfg.stateDir}/slskd";
      mode = "0755";
      user = username;
      group = "music";
    }
    {
      path = "${cfg.stateDir}/lidarr";
      mode = "0755";
      user = username;
      group = "music";
    }
    {
      path = "${cfg.stateDir}/explo";
      mode = "0755";
      user = username;
      group = "music";
    }
    {
      # config.json holds the Lidarr API key.
      path = "${cfg.stateDir}/blissful";
      mode = "0750";
      user = username;
      group = "music";
    }
  ];

  createDirs = pkgs.writeShellScript "music-create-dirs" ''
    set -eu
    ${lib.concatMapStrings (d: ''
      ${pkgs.coreutils}/bin/install -d -m ${d.mode} -o ${d.user} -g ${d.group} ${lib.escapeShellArg d.path}
    '') dirs}
  '';

  containers = [
    "navidrome"
    "koito"
    "slskd"
    "lidarr"
    "explo"
    "blissful"
  ];
in
{
  imports = [
    ./navidrome.nix
    ./koito.nix
    ./slskd.nix
    ./lidarr.nix
    ./explo.nix
    ./blissful.nix
  ];

  options.services.music = {
    libraryDir = lib.mkOption {
      type = lib.types.str;
      default = "/mnt/data/music";
      description = "Navidrome's music folder.";
    };
    downloadsDir = lib.mkOption {
      type = lib.types.str;
      default = "/mnt/data/downloads";
      description = "Downloads waiting to be imported into the library.";
    };
    backupDir = lib.mkOption {
      type = lib.types.str;
      default = "/mnt/data/backups";
      description = "Database backups. Kept on another disk than /var/lib.";
    };
    stateDir = lib.mkOption {
      type = lib.types.str;
      default = "/var/lib/music";
      description = "Container configs and databases (one subdirectory per service).";
    };
    containerUser = lib.mkOption {
      type = lib.types.str;
      default = "${
        toString config.users.users.${username}.uid
      }:${toString config.users.groups.music.gid}";
      description = "UID:GID the music containers run as; owns the shared directories.";
    };
    ports = lib.mkOption {
      type = lib.types.attrsOf lib.types.port;
      default = {
        navidrome = 4533;
        koito = 4110;
        slskd = 5030;
        lidarr = 8686;
        blissful = 7373;
      };
      description = "TCP ports on 127.0.0.1 (the containers use host networking).";
    };
  };

  config = {
    # Docker needs numeric IDs, but with users.mutableUsers = true NixOS
    # leaves them null at eval time. Pin the ones this machine already uses;
    # mkDefault keeps them overridable.
    users.groups.music.gid = lib.mkDefault 984;
    users.users.${username} = {
      uid = lib.mkDefault 1000;
      extraGroups = [ "music" ];
    };

    virtualisation.oci-containers.backend = "docker";

    systemd.tmpfiles.rules = map (d: "d ${d.path} ${d.mode} ${d.user} ${d.group} -") dirs;

    # The containers use BindPaths=-style mounts (BindPaths=, ReadWritePaths=,
    # -v), which need their directories to exist before the mount namespace is
    # set up. tmpfiles only runs at boot and at the very end of a switch
    # (sysinit-reactivation), too late for services restarted during the
    # switch, so create them here first.
    systemd.services = {
      music-dirs = {
        description = "Create the music stack's shared directories";
        unitConfig.RequiresMountsFor = [
          cfg.libraryDir
          cfg.downloadsDir
          cfg.backupDir
        ];
        serviceConfig = {
          Type = "oneshot";
          ExecStart = createDirs;
        };
      };
    }
    // lib.genAttrs (map (name: "docker-${name}") containers) (_: {
      requires = [ "music-dirs.service" ];
      after = [ "music-dirs.service" ];
    });
  };
}
