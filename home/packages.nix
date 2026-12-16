{ pkgs, inputs, ... }:
{
  home.packages = with pkgs; [
    # VPN GUI (github:matswuuu/matswuuu-vpn); connecting elevates through pkexec/polkit
#    inputs.matswuuu-vpn.packages.${pkgs.stdenv.hostPlatform.system}.matswuuu-vpn-app

    # Cursor
    numix-cursor-theme

    # Utils
    brightnessctl
    fastfetch
    htop
    lm_sensors
    wget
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
    cliphist

    oci-cli

    # Wallpaper
    mpvpaper
    awww

    # RGB controller
    openrgb

    # Catppuccin
    catppuccin-kvantum
    catppuccin-kde

    # Social (Telegram is matswuuugram-desktop, see home/modules/telegram)

    # Code stuff
    jetbrains-toolbox
    insomnia
    lazydocker
    claude-code
    # llama-cpp-rocm # llama-cli, llama-server (ROCm/AMD GPU)

    # Java
    visualvm
    eclipse-mat

    # JS
    nodejs

    # Visual
    obs-studio

    bitwarden-desktop
    cryptomator # Encrypted vaults (FUSE)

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
