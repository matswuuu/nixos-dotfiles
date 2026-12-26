{
  config,
  lib,
  pkgs,
  ...
}:
# Navidrome: the music server, in Docker. Listens on 127.0.0.1 only; remote
# clients come through the reverse tunnel (Caddy on ru-1 serves it on its own
# domain).
#   Android: Finamp (Jellyfin API), server URL https://<domain>/jellyfin
#            Tempus (Subsonic API), server URL https://<domain>
#   Linux:   Feishin (home/packages.nix) or the web UI
let
  cfg = config.services.music;
  ph = config.sops.placeholder;

  # The wasm plugin comes from nixpkgs. Mount the plugin package itself:
  # withPlugins wraps navidrome in a symlinkJoin, whose share/plugins only
  # holds symlinks into /nix/store, which the container can't see.
  navidromePlugin = pkgs.pkgsCross.wasi32.navidromePlugins.listenbrainz-daily-playlist;

  # Mirrors ./playlists into <libraryDir>/_playlists, which is only managed
  # here (the directory itself is created by music-dirs.service, see
  # default.nix). `install -C` keeps unchanged files as they are, so a restart
  # doesn't make the scanner re-import them.
  installPlaylists = pkgs.writeShellScript "navidrome-install-playlists" ''
    set -eu
    src=${./playlists}
    dst=${lib.escapeShellArg "${cfg.libraryDir}/_playlists"}
    for f in "$src"/*.nsp; do
      ${pkgs.coreutils}/bin/install -C -m 0644 "$f" "$dst/"
    done
    for f in "$dst"/*.nsp; do
      [ -e "$f" ] || continue
      [ -e "$src/$(${pkgs.coreutils}/bin/basename "$f")" ] || ${pkgs.coreutils}/bin/rm -f "$f"
    done
  '';
in
{
  sops.secrets."music/navidrome/password_encryption_key" = { };
  sops.templates."navidrome.env".content = ''
    ND_PASSWORDENCRYPTIONKEY=${ph."music/navidrome/password_encryption_key"}
  '';

  virtualisation.oci-containers.containers.navidrome = {
    image = "deluan/navidrome:0.65.0";
    # Host networking keeps the 127.0.0.1 URLs between the services intact.
    networks = [ "host" ];
    user = cfg.containerUser;
    volumes = [
      "${cfg.stateDir}/navidrome:/data"
      "${cfg.libraryDir}:/music:ro"
      "${cfg.backupDir}/navidrome:/backup"
      "${navidromePlugin}/share/plugins:/plugins:ro"
    ];
    environmentFiles = [ config.sops.templates."navidrome.env".path ];
    environment = {
      ND_ADDRESS = "127.0.0.1";
      ND_PORT = toString cfg.ports.navidrome;
      ND_MUSICFOLDER = "/music";
      # The file watcher picks up new files within seconds; the nightly scan
      # catches anything it missed.
      ND_SCANNERSCHEDULE = "0 5 * * *";
      ND_BACKUP_PATH = "/backup";
      ND_BACKUP_SCHEDULE = "0 4 * * *";
      ND_BACKUP_COUNT = "7";
      ND_JELLYFIN_ENABLED = "true";
      ND_JELLYFIN_SERVERNAME = "Navidrome";
      # Fetching metadata with a Last.fm key needs Last.fm Pro since
      # 2026-12-01. Artist info and images come from Deezer and ListenBrainz.
      ND_LASTFM_ENABLED = "false";
      # Scrobbles go to Koito, which relays them to ListenBrainz.org.
      ND_LISTENBRAINZ_ENABLED = "true";
      ND_LISTENBRAINZ_BASEURL = "http://127.0.0.1:${toString cfg.ports.koito}/apis/listenbrainz/1/";
      ND_PLUGINS_FOLDER = "/plugins";
    };
  };

  # The library is read-only inside the Navidrome container, so the playlist
  # mirror is installed from a separate unit on the host, before it starts.
  systemd.services.navidrome-playlists = {
    description = "Install the Navidrome playlists";
    requires = [ "music-dirs.service" ];
    after = [ "music-dirs.service" ];
    before = [ "docker-navidrome.service" ];
    serviceConfig = {
      Type = "oneshot";
      ExecStart = installPlaylists;
    };
  };

  systemd.services."docker-navidrome" = {
    requires = [ "navidrome-playlists.service" ];
    after = [ "navidrome-playlists.service" ];
  };
}
