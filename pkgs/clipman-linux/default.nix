{
  lib,
  stdenvNoCC,
  fetchurl,
  makeWrapper,
  wrapGAppsHook4,
  gobject-introspection,
  python3,
  gtk4,
  gtk3,
  keybinder3,
  gdk-pixbuf,
  pango,
  xdotool,
  xprop,
  procps,
  pipewire,
  xdg-utils,
  wofi,
  wl-clipboard,
  libnotify,
}:

let
  python = python3.withPackages (ps: [ ps.pygobject3 ]);
in
stdenvNoCC.mkDerivation (finalAttrs: {
  pname = "clipman-linux";
  version = "3.1.9";

  # Linux desktop client for Clipman Server (https://github.com/OnjLouis/Clipman).
  # A GTK 4 Python front-end plus a statically linked Go backend.
  src = fetchurl {
    url = "https://github.com/OnjLouis/Clipman/releases/download/v${finalAttrs.version}/Clipman-Linux-GUI-${finalAttrs.version}-linux-x86_64.tar.gz";
    hash = "sha256-2N1dNOlcsd4HtQrsEMg0GSZabSVn/42e6Os2li3CLxQ=";
  };

  sourceRoot = "Clipman-Linux-GUI";

  nativeBuildInputs = [
    makeWrapper
    wrapGAppsHook4
    gobject-introspection
  ];

  # Typelibs needed at runtime: GTK 4 for the UI, GTK 3 + Keybinder for the
  # global-hotkey helper (clipman-hotkeys.py).
  buildInputs = [
    gtk4
    gtk3
    keybinder3
    gdk-pixbuf
    pango
  ];

  dontWrapGApps = true;
  dontBuild = true;

  installPhase = ''
    runHook preInstall

    root=$out/share/clipman-linux
    install -Dm755 -t $root clipman.py clipman-hotkeys.py clipman-updater.py
    install -Dm644 -t $root update_service.py context_help.py VERSION BUILD_STAMP Manual.html LICENSE.txt
    install -Dm755 -t $root/libexec libexec/clipman-gui-backend
    install -Dm644 -t $root/sounds sounds/*.wav

    install -Dm644 -t $out/share/applications me.onj.clipman.linux.desktop
    install -Dm644 me.onj.clipman.linux.png $out/share/icons/hicolor/256x256/apps/me.onj.clipman.linux.png
    install -Dm644 -t $out/share/metainfo me.onj.clipman.linux.metainfo.xml
    install -Dm644 -t $out/share/mime/packages me.onj.clipman.linux.xml

    install -Dm755 ${./clipman-cli.py} $root/clipman-cli.py

    runHook postInstall
  '';

  # clipman.py spawns the hotkey helper via sys.executable, so the wrapped
  # environment (GI_TYPELIB_PATH etc.) is inherited by it.
  postFixup = ''
    makeWrapper ${python}/bin/python3 $out/bin/clipman-linux \
      "''${gappsWrapperArgs[@]}" \
      --add-flags $out/share/clipman-linux/clipman.py \
      --set CLIPMAN_GUI_BACKEND $out/share/clipman-linux/libexec/clipman-gui-backend \
      --prefix PATH : ${
        lib.makeBinPath [
          xdotool
          xprop
          procps
          pipewire
          xdg-utils
        ]
      }

    # Headless picker / clipboard watcher (wofi + wl-clipboard).
    makeWrapper ${python3}/bin/python3 $out/bin/clipman-cli \
      --add-flags $out/share/clipman-linux/clipman-cli.py \
      --set CLIPMAN_GUI_BACKEND $out/share/clipman-linux/libexec/clipman-gui-backend \
      --prefix PATH : ${
        lib.makeBinPath [
          wofi
          wl-clipboard
          libnotify
        ]
      }
  '';

  meta = {
    description = "Accessible clipboard history client for Clipman Server";
    homepage = "https://github.com/OnjLouis/Clipman";
    license = lib.licenses.mit;
    platforms = [ "x86_64-linux" ];
    sourceProvenance = with lib.sourceTypes; [
      fromSource
      binaryNativeCode
    ];
    mainProgram = "clipman-linux";
  };
})
