{
  config,
  lib,
  pkgs,
  ...
}:
# Blissful: downloads single missing tracks/albums of Lidarr releases from
# YouTube Music, SoundCloud, Bandcamp... (yt-dlp) and moves them into the
# artist's folder in library/, then triggers a Lidarr rescan. Web UI on
# 127.0.0.1:7373, in Docker.
#
# The upstream image (angablade/blissful) is stale - its yt-dlp breaks as
# YouTube changes - and runs Flask with debug=True (the Werkzeug debugger is
# a remote shell) on 0.0.0.0 with CORS open to every site. So build the image
# from the pinned source with nixpkgs' yt-dlp instead, bound to localhost,
# without the debugger, and with CORS limited to Lidarr's origin (needed by
# the userscript).
#
# First start: in the web UI, Lidarr tab: URL http://127.0.0.1:8686 and the
# API key from Lidarr (Settings → General). The Userscript tab has a script
# for Tampermonkey that adds download buttons to Lidarr's album pages.
# Settings live in stateDir/blissful/config.json.
let
  cfg = config.services.music;
  stateDir = "${cfg.stateDir}/blissful";
  downloadDir = "${cfg.downloadsDir}/blissful";
  port = cfg.ports.blissful;
  lidarrOrigins = [
    "http://127.0.0.1:${toString cfg.ports.lidarr}"
    "http://localhost:${toString cfg.ports.lidarr}"
  ];

  src = pkgs.fetchFromGitHub {
    owner = "Angablade";
    repo = "Blissful";
    rev = "03b853fa8e05ba4c796adba74aa7f2e9d1e6c415";
    hash = "sha256-JB+n6qJ7aq8Nq/N6jUjkGaTo6JrTD7HwAxFT6SqLXP8=";
  };

  python = pkgs.python3.withPackages (ps: [
    ps.flask
    ps.flask-cors
    ps.requests
    ps.yt-dlp
  ]);

  # The app reads config.json, downloads/, docs/ and static/ relative to the
  # working directory. Make /app a tree of symlinks: code from the store,
  # config and downloads pointing at the writable volumes.
  app = pkgs.runCommand "blissful-app" { } ''
    cp -r ${src}/Blissful $out
    chmod -R u+w $out
    substituteInPlace $out/Blissful.py \
      --replace-fail "app.run(host='0.0.0.0', port=port, debug=True)" \
                     "app.run(host='127.0.0.1', port=port, debug=False)" \
      --replace-fail "CORS(app)" \
                     ${lib.escapeShellArg "CORS(app, origins=${builtins.toJSON lidarrOrigins})"}
    rm -rf $out/promo $out/downloads $out/config.json
    ln -s ${stateDir}/config.json $out/config.json
    ln -s ${downloadDir} $out/downloads
  '';

  image = pkgs.dockerTools.buildLayeredImage {
    name = "blissful";
    tag = "latest";
    contents = [
      python
      pkgs.ffmpeg-headless
      # yt-dlp needs a JS runtime for YouTube's challenges.
      pkgs.deno
      pkgs.cacert
      pkgs.bash
      pkgs.coreutils
    ];
    config = {
      # umask: imported files stay writable for the music group, like Lidarr's.
      Entrypoint = [
        "${pkgs.bash}/bin/bash"
        "-c"
        "umask 0002 && exec ${python}/bin/python ${app}/Blissful.py"
      ];
      WorkingDir = "${app}";
      Env = [
        "HOME=${stateDir}"
        "PORT=${toString port}"
        "PYTHONUNBUFFERED=1"
        "PYTHONDONTWRITEBYTECODE=1"
        "SSL_CERT_FILE=${pkgs.cacert}/etc/ssl/certs/ca-bundle.crt"
        "PATH=${
          lib.makeBinPath [
            python
            pkgs.ffmpeg-headless
            pkgs.deno
            pkgs.coreutils
          ]
        }"
      ];
    };
  };
in
{
  virtualisation.oci-containers.containers.blissful = {
    image = "blissful:latest";
    imageFile = image;
    networks = [ "host" ];
    user = cfg.containerUser;
    volumes = [
      "${stateDir}:${stateDir}"
      "${downloadDir}:${downloadDir}"
      # Same path as in Lidarr, so Lidarr's artist paths work unmapped.
      "${cfg.libraryDir}/library:${cfg.libraryDir}/library"
    ];
  };
}
