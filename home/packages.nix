{ pkgs, inputs, ... }:
{
  home.packages = with pkgs; [
    inputs.matswuuu-vpn.packages.${pkgs.stdenv.hostPlatform.system}.matswuuu-vpn-app
    inputs.korsai.packages.${pkgs.stdenv.hostPlatform.system}.korsai # Rust anti-slop linter

    # Cursor
    numix-cursor-theme

    # Utils
    brightnessctl
    fastfetch
    htop
    lm_sensors
    git
    gh # GitHub CLI
    sshuttle
    traceroute
    mtr
    libmtp
    gvfs
    glib # gio mount mtp://... for Android phones
    android-tools # adb, fastboot
    android-file-transfer # aft-mtp-mount + GUI, more reliable than libmtp alone
    go-mtpfs # FUSE mount: go-mtpfs ~/mnt/phone
    usbutils
    upower
    playerctl
    jq # Json parser
    jc # Json parser
    unzip
    overskride # Bluetooth manager
    yt-dlp
    ffmpeg
    gcc
    ripgrep
    ncdu # cli disk analyzer
    pwgen # cli password generator
    mpv # video player
    feishin # Navidrome client (nixos/services/music)
    speedtest-cli # Internet speed test
    sshpass # Non-interactive ssh password auth
    iptables
    nftables
    tcpdump
    translate-shell # Translator
    moreutils
    psmisc
    lsof
    dnsutils
    file
    trash-cli # rm replacement: moves files to the XDG trash instead of deleting
    nixfmt-tree # nix formatter

    alacritty # Terminal
    kitty # 2nd terminal for yazi

    gtk3
    gtk4
    adw-gtk3

    # Qt
    qt6.qtdeclarative

    # Wayland
    wofi
    wl-clipboard

    # Wallpaper
    mpvpaper
    awww

    # Catppuccin
    catppuccin-kvantum
    catppuccin-kde

    # Code stuff
    insomnia
    claude-code

    # Java
    eclipse-mat

    # JS
    nodejs
    pnpm

    # Visual
    obs-studio

    bitwarden-desktop

    # Crypto: only the wallet (no local monerod), pointed at a remote node by default.
    # Pass --daemon-address yourself to override.
    (writeShellScriptBin "monero-wallet-cli" ''
      for arg in "$@"; do
        case "$arg" in --daemon-address*|--daemon-host*) exec ${monero-cli}/bin/monero-wallet-cli "$@" ;; esac
      done
      exec ${monero-cli}/bin/monero-wallet-cli --daemon-address xmr-node.cakewallet.com:18081 "$@"
    '')

    # Gaming
    steam
    umu-launcher
    protontricks
    protonup-qt

    rnote

    # https://github.com/NixOS/nixpkgs/issues/513245
    (lutris.override {
      # Intercept buildFHSEnv to modify target packages
      buildFHSEnv =
        args:
        pkgs.buildFHSEnv (
          args
          // {
            multiPkgs =
              envPkgs:
              let
                # Fetch original package list
                originalPkgs = args.multiPkgs envPkgs;

                # Disable tests for openldap
                customLdap = envPkgs.openldap.overrideAttrs (_: {
                  doCheck = false;
                });
              in
              # Replace broken openldap with the custom one
              builtins.filter (p: (p.pname or "") != "openldap") originalPkgs ++ [ customLdap ];
          }
        );
    })
  ];
}
