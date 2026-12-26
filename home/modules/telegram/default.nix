{
  config,
  lib,
  pkgs,
  inputs,
  ...
}:
let
  cfg = config.programs.matswuuugram;
  json = pkgs.formats.json { };

  secret = name: config.sops.secrets."telegram/${name}".path;

  # Pinned by the flake input's own lock, so CI builds match exactly.
  unwrapped =
    inputs.matswuuugram-desktop.packages.${pkgs.stdenv.hostPlatform.system}.matswuuugram-desktop;

  # Writes cfg.settings into tdata/settingss (see settings.py).
  applySettings = pkgs.writeShellScript "matswuuugram-apply-settings" ''
    tdata="''${XDG_DATA_HOME:-$HOME/.local/share}/TelegramDesktop/tdata"
    exec ${pkgs.python3.withPackages (ps: [ ps.pycryptodome ])}/bin/python3 -I \
      ${./settings.py} apply "$tdata" ${json.generate "matswuuugram-settings.json" cfg.settings}
  '';

  # API credentials are read from sops at launch, so they never enter the Nix store.
  # Settings are applied only when no instance is running (a running one
  # would overwrite them on exit; a second launch just activates it). The
  # wrapper script itself is also named Telegram, hence the $$ filter.
  matswuuugram-desktop = pkgs.symlinkJoin {
    name = "matswuuugram-desktop";
    paths = [ unwrapped ];
    nativeBuildInputs = [ pkgs.makeWrapper ];
    postBuild = ''
      wrapProgram $out/bin/Telegram \
        --run 'f=${secret "api_id"}; [ -r "$f" ] && export TDESKTOP_API_ID="$(cat "$f")"' \
        --run 'f=${secret "api_hash"}; [ -r "$f" ] && export TDESKTOP_API_HASH="$(cat "$f")"' \
        --run '${pkgs.procps}/bin/pgrep -u "$(${pkgs.coreutils}/bin/id -u)" -x "Telegram|\.Telegram-wrapp" | ${pkgs.gnugrep}/bin/grep -qvx "$$" || ${applySettings}'

      for service in $out/share/dbus-1/services/*.service; do
        target=$(readlink -f "$service")
        rm "$service"
        sed "s|^Exec=.*/bin/Telegram|Exec=$out/bin/Telegram|" "$target" > "$service"
      done
    '';
  };
in
{
  options.programs.matswuuugram.settings = lib.mkOption {
    inherit (json) type;
    default = { };
    description = ''
      Global Telegram settings, written into tdata/settingss on every launch.
        top:        top-level blocks (settings.py TOP), e.g. scalePercent
        app:        Core::Settings fields (settings.py APP); bools are fine,
                    speeds are raw (x100, negative = toggle off)
        nightTheme: path of a .tdesktop-theme applied as the night theme
        prefFiles:  fork prefs read from files at launch (for secrets)
      `python3 settings.py dump <tdata>` prints the current values.
    '';
  };

  config = {
    sops.secrets = {
      "telegram/api_id" = { };
      "telegram/api_hash" = { };
      "telegram/groq_api_key" = { };
    };

    home.packages = [ matswuuugram-desktop ];

    # Synced from the live matswuuugram tdata (Dec 2026). The theme comes from cutefox.
    programs.matswuuugram.settings = {
      top = {
        scalePercent = 100;
        autoStart = false;
        startMinimized = false;
        sendToMenu = false;
        powerSaving = 0;
      };
      app = {
        # Notifications
        soundNotify = false;
        desktopNotify = false;
        flashBounceNotify = false;
        notifyView = 0; # show name and message
        nativeNotifications = 0; # default
        notificationsCount = 3;
        notificationsCorner = 2; # bottom right
        notificationsVolume = 100;
        notifyFromAll = true; # all accounts
        notifyAboutPinned = true;
        includeMutedCounter = false;
        includeMutedCounterFolders = false;
        countUnreadMessages = true;
        skipToastsInFocus = false;

        # Chats
        sendSubmitWay = 0; # Enter sends
        sendFilesWay = 0;
        replaceEmoji = true;
        suggestEmoji = true;
        suggestAnimatedEmoji = true;
        suggestStickersByEmoji = true;
        largeEmoji = true;
        loopAnimatedStickers = true;
        cornerReaction = true;
        cornerReply = true;
        quickDialogAction = 5;
        chatQuickAction = 0;
        systemTextReplace = true;
        spellcheckerEnabled = true;
        autoDownloadDictionaries = true;
        dictionariesEnabled = [ 75 ]; # QLocale::English
        translateButtonEnabled = false;
        translateChatEnabled = true;
        askDownloadPath = false;
        recordVideoMessages = false;
        pullToNextChannel = true;

        # Media
        songVolume = 0.9;
        videoVolume = 0.9;
        videoPlaybackSpeed = -120;
        voicePlaybackSpeed = -120;
        audioPlaybackSpeed = -120;
        videoQuality = 0; # auto
        hardwareAcceleratedVideo = false;
        callAudioDuckingEnabled = true;

        # Window and layout
        adaptiveForWide = true;
        nativeWindowFrame = true; # Qt's window frame instead of Telegram's own title bar
        workMode = 0; # window and tray
        closeBehavior = 0;
        trayIconMonochrome = true;
        thirdSectionInfoEnabled = true;
        dialogsWithChatWidthRatio = 0.295135;
        dialogsNoChatWidthRatio = 0.295135;
        chatFiltersHorizontal = true;
        chatFiltersTabsMode = 0;
        mainMenuAccountsShown = false;
        tabbedSelectorSectionEnabled = false;
        hideChatName = false;
        hideAccountName = false;
        hideTotalUnread = false;
        systemDarkModeEnabled = false;
        systemAccentColorEnabled = false;
        disableOpenGL = false;
        ignoreBatterySaving = false;

        # Privacy
        autoLock = 3600;
        moderateModeEnabled = false;

        # Fork-specific toggles, merged into the prefs map ("\x01" = on).
        prefs = {
          chat-list-on-right = builtins.fromJSON ''"\u0001"'';
          hide-sponsored-messages = builtins.fromJSON ''"\u0001"'';
          hide-typing-indicator = builtins.fromJSON ''"\u0001"'';
        };
      };
      prefFiles."speech.groq_api_key" = secret "groq_api_key";
    };
  };
}
