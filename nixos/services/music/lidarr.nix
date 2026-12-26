{
  config,
  lib,
  pkgs,
  username,
  ...
}:
# Lidarr: monitors artists (MusicBrainz) and grabs their new releases into
# library/, in Docker (linuxserver/lidarr).
#
# Sources come from the Tubifarry plugin (System → Plugins): slskd first,
# YouTube as fallback. The plugin and all other settings live in Lidarr's own
# database under stateDir/lidarr. The shared Lidarr metadata server is still
# unreliable at searching by name (Lidarr issue #5498); if an artist doesn't
# come up, search for `lidarr:<MusicBrainz artist ID>`.
#
# Tubifarry's YouTube downloader needs the ffmpeg/ffprobe and node binaries
# inside the container. The linuxserver image has neither (only ffmpeg
# libraries), so mount them from the Nix store along with /nix/store for
# their glibc loader and libraries.
let
  cfg = config.services.music;
  ffmpegBin = lib.getBin pkgs.ffmpeg-headless;
in
{
  virtualisation.oci-containers.containers.lidarr = {
    image = "linuxserver/lidarr:latest";
    networks = [ "host" ];
    volumes = [
      "${cfg.stateDir}/lidarr:/config"
      "${cfg.libraryDir}/library:${cfg.libraryDir}/library"
      "${cfg.downloadsDir}:${cfg.downloadsDir}"
      "/nix/store:/nix/store:ro"
      "${ffmpegBin}/bin/ffmpeg:/usr/local/bin/ffmpeg:ro"
      "${ffmpegBin}/bin/ffprobe:/usr/local/bin/ffprobe:ro"
      "${pkgs.nodejs}/bin/node:/usr/local/bin/node:ro"
    ];
    environment = {
      # Imported files stay writable for the music group (you, Explo).
      PUID = toString config.users.users.${username}.uid;
      PGID = toString config.users.groups.music.gid;
      UMASK = "0002";
      TZ = config.time.timeZone;
    };
  };
}
