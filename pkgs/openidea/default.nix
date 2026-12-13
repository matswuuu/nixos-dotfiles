{
  lib,
  appimageTools,
  fetchurl,
  libgpg-error,
}:

let
  pname = "openidea";
  version = "0.1.59";

  src = fetchurl {
    url = "https://github.com/l0ng-ai/openidea/releases/download/v${version}/OpenIDEA_${version}_amd64.AppImage";
    hash = "sha256-VDby2KPGzyWQO7rwNNS7brIOatqNdUzEEGabs8LoySs=";
  };

  contents = appimageTools.extract { inherit pname version src; };

  # appimageTools.wrapType2 builds the derivation from its arguments, so the
  # resulting `version`/`src` attributes carry no source position. nix-update
  # needs one to know which file to rewrite, so point it at the real position
  # of `src` in this file:
  #   nix run nixpkgs#nix-update -- --flake openidea
  updateTarget = { inherit version src; };
  srcPos = builtins.unsafeGetAttrPos "src" updateTarget;
in
appimageTools.wrapType2 {
  inherit pname version src;

  # The AppImage bundles libgcrypt.so.20 but not libgpg-error.so.0, which it
  # expects the host distribution to provide.
  extraPkgs = pkgs: [ libgpg-error ];

  extraInstallCommands = ''
    install -Dm644 ${contents}/OpenIDEA.desktop $out/share/applications/openidea.desktop
    # Upstream entry takes no file arguments and declares no MIME types, so it
    # cannot be used as a file handler. Pass files through and advertise text.
    substituteInPlace $out/share/applications/openidea.desktop \
      --replace-fail "Exec=openidea" "Exec=openidea %F"
    echo "MimeType=text/plain;text/x-csrc;text/x-chdr;text/x-c++src;text/x-c++hdr;text/x-java;text/x-python;text/x-script.python;text/x-shellscript;text/x-makefile;text/x-cmake;text/markdown;text/x-markdown;text/css;text/javascript;text/x-typescript;text/x-rust;text/x-go;text/x-kotlin;text/x-nix;text/x-lua;text/x-log;text/csv;text/xml;application/json;application/xml;application/x-yaml;application/toml;application/x-shellscript;application/javascript;application/x-wine-extension-ini;" \
      >> $out/share/applications/openidea.desktop
    cp -r ${contents}/usr/share/icons $out/share/icons
  '';

  meta = {
    description = "AI-native IDE with an IntelliJ-style editor";
    homepage = "https://github.com/l0ng-ai/openidea";
    platforms = [ "x86_64-linux" ];
    mainProgram = "openidea";
    position = "${srcPos.file}:${toString srcPos.line}";
  };
}
