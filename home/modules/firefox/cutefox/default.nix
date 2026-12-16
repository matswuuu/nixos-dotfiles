# cutefox: a cute Firefox built around anime wallpapers that rotate every
# 5 minutes. The wallpaper sits behind the whole window, the new tab page
# and Firefox's own pages, and everything is recolored from its palette:
#   - Pywalfox themes toolbars, fields and popups from pywal's colors,
#   - theme.css (generated into the profile's chrome/ folder) carries the
#     --cute-* variables used by userChrome.css and userContent.css.
#     Both @import it, so it applies at startup; autoconfig also re-registers
#     it on every change, so a rotation shows up without a restart.
#   - telegram.py builds a matching Telegram (materialgram) theme,
#   - discord.css (on top of midnight) does the same for Discord/Vesktop.
#   - opencode.py builds a matching OpenCode CLI theme (colors only).
# Only Firefox, Telegram, Discord and OpenCode follow the wallpaper; the
# rest of the system stays Catppuccin.
{
  config,
  lib,
  pkgs,
  ...
}:

let
  dataDir = "${config.xdg.dataHome}/cutefox";
  profileDir = "${config.home.homeDirectory}/${config.programs.firefox.profilesPath}/${config.programs.firefox.profiles.default.path}";
  themeCss = "${profileDir}/chrome/cutefox-theme.css";
  # Symlink this to the cutefox folder of your checkout for live userChrome.css
  # editing (see the dev hot reload in extraPrefs).
  devDir = "${dataDir}/dev";

  # Points straight at the store file: Firefox resolves symlinks, and the URL
  # must match exactly for it to count as an "initial page" (empty URL bar).
  newTabUrl = "file://${./newtab.html}";

  # Telegram follows the wallpaper too: telegram.py turns the palette and
  # wallpaper into a .tdesktop-theme at this path. matswuuugram-desktop has
  # it set as its night theme declaratively (programs.matswuuugram.settings
  # below); in materialgram, apply it once by hand: Settings -> Chat
  # Settings -> Chat background -> "Choose from file". Telegram then watches
  # the applied path and re-applies it whenever a rotation replaces it.
  telegramTheme = "${dataDir}/cutefox.tdesktop-theme";
  # Discord follows it as well: cutefox-rotate writes discord.css plus the
  # current colors as cutefox.css into each client's Vencord/Equicord themes
  # folder, next to a copy of the wallpaper (served to Discord as
  # vencord:///themes/...). Vencord reloads themes when that folder changes.
  nixcord = config.programs.nixcord;
  discordThemeDirs =
    lib.optional nixcord.vesktop.enable "${nixcord.vesktop.configDir}/themes"
    ++ lib.optional nixcord.discord.enable "${nixcord.configDir}/themes";

  # OpenCode too, colors only: opencode.py writes a theme into OpenCode's
  # global themes folder (the file name is the theme name), and
  # programs.opencode.cli selects it below. Running TUIs re-read their themes
  # on SIGUSR2, so cutefox-rotate signals them after every rotation.
  opencodeTheme = "${config.xdg.configHome}/opencode/themes/cutefox.json";

  # discord.css with the configured wallpaper anchor appended (a later
  # body rule, so it wins over the default in the file).
  wallAligns = {
    "top-left" = "left top";
    "top" = "center top";
    "top-right" = "right top";
    "left" = "left center";
    "center" = "center center";
    "right" = "right center";
    "bottom-left" = "left bottom";
    "bottom" = "center bottom";
    "bottom-right" = "right bottom";
  };
  discordCss = pkgs.writeText "cutefox-discord.css" ''
    ${builtins.readFile ./discord.css}
    body {
      --cute-wall-position: ${wallAligns.${config.cutefox.discord.wallpaperAlign}};
    }
  '';

  # materialgram's own dark theme, the palette telegram.py recolors.
  telegramBase = pkgs.runCommand "cutefox-telegram-base" { nativeBuildInputs = [ pkgs.unzip ]; } ''
    unzip -p ${lib.escapeShellArg "${pkgs.materialgram.unwrapped.src}/Telegram/Resources/Google Dark.tdesktop-theme"} colors.tdesktop-theme > $out
  '';

  # Picks a wallpaper, generates its palette with pywal (colors only: no
  # wallpaper, terminal or tty changes), writes theme.css and tells Pywalfox
  # to re-theme the running browser.
  #   cutefox-rotate          random different wallpaper (what the timer runs)
  #   cutefox-rotate refresh  re-apply the current one
  #   cutefox-rotate <name>   a specific file from the wallpapers folder
  rotate = pkgs.writeShellApplication {
    name = "cutefox-rotate";
    runtimeInputs = with pkgs; [
      pywal16
      pywalfox-native
      jq
      coreutils
      findutils
      gawk
      procps
      (python3.withPackages (ps: [ ps.pillow ]))
    ];
    text = ''
      data=${lib.escapeShellArg dataDir}
      theme=${lib.escapeShellArg themeCss}
      cache="''${XDG_CACHE_HOME:-$HOME/.cache}"
      current="$(cat "$data/current" 2>/dev/null || true)"

      mapfile -t walls < <(find -L "$data/wallpapers" -maxdepth 1 -type f \
        \( -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.png' -o -iname '*.webp' \) | sort)
      if [ "''${#walls[@]}" -eq 0 ]; then
        echo "cutefox: no wallpapers in $data/wallpapers" >&2
        exit 1
      fi

      case "''${1:-next}" in
        next)
          img="''${walls[0]}"
          if [ "''${#walls[@]}" -gt 1 ]; then
            img="$current"
            while [ "$img" = "$current" ]; do
              img="''${walls[RANDOM % ''${#walls[@]}]}"
            done
          fi
          ;;
        refresh)
          img="''${current:-''${walls[0]}}"
          ;;
        *)
          img="$data/wallpapers/$1"
          ;;
      esac
      [ -f "$img" ] || { echo "cutefox: no such wallpaper: $img" >&2; exit 1; }

      wal -i "$img" -n -s -t -e -q

      mkdir -p "$(dirname "$theme")"
      jq -r --arg wall "file://$img" -f ${./theme.jq} "$cache/wal/colors.json" > "$theme.tmp"
      mv "$theme.tmp" "$theme"
      printf '%s\n' "$img" > "$data/current"

      # Fails when Firefox (and so the Pywalfox daemon) isn't running; the
      # extension picks up the colors on its next start anyway.
      pywalfox update >/dev/null 2>&1 || true

      python3 -I ${./telegram.py} ${telegramBase} "$cache/wal/colors.json" "$img" \
        ${lib.escapeShellArg telegramTheme} \
        || echo "cutefox: telegram theme failed" >&2

      if python3 -I ${./opencode.py} "$cache/wal/colors.json" ${lib.escapeShellArg opencodeTheme}; then
        # Only processes that catch SIGUSR2 (bit 12 of SigCgt): the TUIs
        # do, `opencode serve` doesn't, and an uncaught SIGUSR2 kills it.
        for pid in $(pgrep -u "$(id -u)" opencode || true); do
          cgt="$(awk '/^SigCgt:/ { print $2 }' "/proc/$pid/status" 2>/dev/null || true)"
          if [ -n "$cgt" ] && (( 0x$cgt & 0x800 )); then
            kill -USR2 "$pid" 2>/dev/null || true
          fi
        done
      else
        echo "cutefox: opencode theme failed" >&2
      fi

      # Wallpaper first, then the theme pointing at it; ?v= makes Discord
      # fetch the new image instead of its cached copy.
      wall="cutefox-wall.''${img##*.}"
      stamp="$(date +%s)"
      for themes in ${lib.escapeShellArgs discordThemeDirs}; do
        mkdir -p "$themes"
        cp "$img" "$themes/.$wall.tmp"
        mv "$themes/.$wall.tmp" "$themes/$wall"
        find "$themes" -maxdepth 1 -name 'cutefox-wall.*' ! -name "$wall" -delete
        {
          cat ${discordCss}
          jq -r --arg wall "vencord:///themes/$wall?v=$stamp" -f ${./theme.jq} "$cache/wal/colors.json"
        } > "$themes/.cutefox.css.tmp"
        mv "$themes/.cutefox.css.tmp" "$themes/cutefox.css"
      done
      echo "cutefox: $(basename "$img")"
    '';
  };

  # Pywalfox's native host, registered declaratively instead of via
  # `pywalfox install` (which writes into ~/.mozilla).
  pywalfoxHost = pkgs.runCommand "pywalfox-native-host" { } ''
    mkdir -p $out/lib/mozilla/native-messaging-hosts
    cat > $out/lib/mozilla/native-messaging-hosts/pywalfox.json <<EOF
    {
      "name": "pywalfox",
      "description": "Automatically theme your browser using the colors generated by Pywal",
      "path": "${pkgs.writeShellScript "pywalfox-start" "exec ${pkgs.pywalfox-native}/bin/pywalfox start"}",
      "type": "stdio",
      "allowed_extensions": [ "pywalfox@frewacom.org" ]
    }
    EOF
  '';

  # Both stylesheets start by importing the generated theme. Absolute URL:
  # userChrome/userContent are symlinks into the store, and Firefox resolves
  # those, so a relative import would look in the store.
  withTheme = file: ''
    @import url("file://${themeCss}");
    ${builtins.readFile file}
  '';
in
{
  options.cutefox.discord.wallpaperAlign = lib.mkOption {
    type = lib.types.enum (builtins.attrNames wallAligns);
    default = "center";
    example = "top-left";
    description = ''
      Which part of the wallpaper stays in view in Discord when it's
      cropped to fill the window.
    '';
  };

  config = {
    home.packages = [
      rotate
      pkgs.nunito # rounded UI font used by userChrome.css and userContent.css
    ];
    fonts.fontconfig.enable = true;

    xdg.dataFile."cutefox/wallpapers" = {
      source = ../../../../wallpapers;
      recursive = true;
    };

    # Pywalfox themes Firefox now; drop catppuccin's Firefox Color theme.
    catppuccin.firefox.enable = false;

    # Appended to mozilla.cfg by ../default.nix.
    firefox.extraPrefs = ''
      // Firefox has no pref for a custom new tab URL.
      try {
        const { AboutNewTab } = ChromeUtils.importESModule("resource:///modules/AboutNewTab.sys.mjs");
        AboutNewTab.newTabURL = "${newTabUrl}";
      } catch (e) {
        Services.console.logStringMessage("cutefox: could not set new tab URL: " + e);
      }

      // See-through new tab page: the tab showing it is marked transparent,
      // so the page shows the window's own wallpaper behind it and lines
      // up with the wallpaper around the bars. Only that page: other sites
      // without a background of their own would otherwise turn see-through.
      // Firefox resets the attribute on every page change before calling
      // tab progress listeners, so this one gets the last word.
      try {
        const newTab = "${newTabUrl}";
        const watch = (win) => {
          if (!win.gBrowser || win.cutefoxTransparent) return;
          win.cutefoxTransparent = true;
          win.gBrowser.addTabsProgressListener({
            onLocationChange(browser, webProgress, request, location) {
              if (webProgress.isTopLevel) {
                browser.toggleAttribute("transparent", location.spec === newTab);
              }
            },
          });
          for (const browser of win.gBrowser.browsers) {
            browser.toggleAttribute("transparent", browser.currentURI?.spec === newTab);
          }
        };
        Services.obs.addObserver((win) => watch(win), "browser-delayed-startup-finished");
        for (const win of Services.wm.getEnumerator("navigator:browser")) watch(win);
      } catch (e) {
        Services.console.logStringMessage("cutefox: transparent new tab failed: " + e);
      }

      // The launcher's current width as --cute-launcher-width on the window,
      // so userChrome.css can move the find bar out from under the expanded
      // launcher. Firefox only exposes the collapsed width to CSS.
      try {
        const track = (win) => {
          const container = win.document.getElementById("sidebar-container");
          if (!container || win.cutefoxLauncherWidth) return;
          win.cutefoxLauncherWidth = true;
          new win.ResizeObserver(([entry]) => {
            win.document.documentElement.style.setProperty(
              "--cute-launcher-width", entry.borderBoxSize[0].inlineSize + "px");
          }).observe(container);
        };
        Services.obs.addObserver((win) => track(win), "browser-delayed-startup-finished");
        for (const win of Services.wm.getEnumerator("navigator:browser")) track(win);
      } catch (e) {
        Services.console.logStringMessage("cutefox: launcher width failed: " + e);
      }

      // Ctrl+F toggles the find bar: when it's already open (in normal mode,
      // not quick find), the find command closes it instead of refocusing it.
      // Caught on its way down to Firefox's own handler, which then never
      // sees it.
      try {
        const toggleFind = (win) => {
          if (!win.gBrowser || win.cutefoxFindToggle) return;
          win.cutefoxFindToggle = true;
          win.document.addEventListener("command", (event) => {
            if (event.target.id !== "cmd_find" || !win.gBrowser.isFindBarInitialized()) return;
            const findBar = win.gBrowser.getCachedFindBar();
            if (!findBar || findBar.hidden || findBar.findMode !== findBar.FIND_NORMAL) return;
            event.stopPropagation();
            findBar.close();
          }, true);
        };
        Services.obs.addObserver((win) => toggleFind(win), "browser-delayed-startup-finished");
        for (const win of Services.wm.getEnumerator("navigator:browser")) toggleFind(win);
      } catch (e) {
        Services.console.logStringMessage("cutefox: find toggle failed: " + e);
      }

      // Live theme: whenever theme.css changes, register it again as a
      // user sheet for all windows and pages. It goes in as a data: URI
      // with a doubled :root, so it beats the copy @import-ed at startup.
      try {
        const timers = ChromeUtils.importESModule("resource://gre/modules/Timer.sys.mjs");
        // IOUtils isn't defined in the autoconfig scope; the module global has it.
        const { IOUtils } = Cu.getGlobalForObject(timers);
        const sss = Cc["@mozilla.org/content/style-sheet-service;1"].getService(Ci.nsIStyleSheetService);
        const path = "${themeCss}";
        let sheet = null;
        let stamp = 0;
        const reload = async () => {
          try {
            const { lastModified } = await IOUtils.stat(path);
            if (lastModified === stamp) return;
            stamp = lastModified;
            const css = (await IOUtils.readUTF8(path)).replace(":root {", ":root:root {");
            const uri = Services.io.newURI("data:text/css;charset=utf-8," + encodeURIComponent(css));
            sss.loadAndRegisterSheet(uri, sss.USER_SHEET);
            if (sheet) sss.unregisterSheet(sheet, sss.USER_SHEET);
            sheet = uri;
          } catch (e) {
            // No theme.css yet; the rotate timer creates it.
          }
        };
        reload();
        timers.setInterval(reload, 5000);
      } catch (e) {
        Services.console.logStringMessage("cutefox: live theme failed: " + e);
      }

      // Dev hot reload, opt-in: when ${devDir}/userChrome.css exists
      // (symlink ${devDir} to the cutefox folder in your checkout), it is
      // re-registered every second as it changes, and the profile's own
      // userChrome.css is disabled in every window so the live copy wins
      // (service sheets come before profile sheets in the cascade).
      // Remove the symlink and the baked-in copy takes over again.
      try {
        const timers = ChromeUtils.importESModule("resource://gre/modules/Timer.sys.mjs");
        const { IOUtils, InspectorUtils } = Cu.getGlobalForObject(timers);
        const sss = Cc["@mozilla.org/content/style-sheet-service;1"].getService(Ci.nsIStyleSheetService);
        const path = "${devDir}/userChrome.css";
        let sheet = null;
        let stamp = 0;
        const setProfileSheet = (enabled) => {
          for (const win of Services.wm.getEnumerator(null)) {
            try {
              for (const s of InspectorUtils.getAllStyleSheets(win.document, false)) {
                if (s.href && !s.href.startsWith("data:") && s.href.endsWith("/userChrome.css")) {
                  s.disabled = !enabled;
                }
              }
            } catch (e) {
              // Window still loading; the next tick catches it.
            }
          }
        };
        const tick = async () => {
          let lastModified;
          try {
            ({ lastModified } = await IOUtils.stat(path));
          } catch (e) {
            if (sheet) {
              sss.unregisterSheet(sheet, sss.USER_SHEET);
              sheet = null;
              stamp = 0;
              setProfileSheet(true);
            }
            return;
          }
          setProfileSheet(false);
          if (lastModified === stamp) return;
          stamp = lastModified;
          // Chrome only: a service sheet would otherwise apply to web pages.
          // The theme variables come from the live theme sheet above.
          const css = '@-moz-document url-prefix("chrome://") {\n'
            + (await IOUtils.readUTF8(path)) + "\n}\n";
          const uri = Services.io.newURI("data:text/css;charset=utf-8," + encodeURIComponent(css));
          sss.loadAndRegisterSheet(uri, sss.USER_SHEET);
          if (sheet) sss.unregisterSheet(sheet, sss.USER_SHEET);
          sheet = uri;
          Services.console.logStringMessage("cutefox: reloaded dev userChrome.css");
        };
        timers.setInterval(() => tick().catch((e) => Services.console.logStringMessage("cutefox: dev reload failed: " + e)), 1000);
      } catch (e) {
        Services.console.logStringMessage("cutefox: dev reload setup failed: " + e);
      }
    '';

    programs.nixcord.config.enabledThemes = [ "cutefox.css" ];

    programs.matswuuugram.settings.nightTheme = telegramTheme;

    # Until the first rotation writes the theme, OpenCode falls back to its
    # default one. Dark only: the theme has no light palette.
    programs.opencode.cli.theme = {
      name = "cutefox";
      mode = "dark";
    };

    programs.firefox = {
      nativeMessagingHosts = [ pywalfoxHost ];

      profiles.default = {
        userChrome = withTheme ./userChrome.css;
        userContent = withTheme ./userContent.css;
        settings = {
          "browser.startup.homepage" = newTabUrl;
          "browser.tabs.hoverPreview.enabled" = true;
        };
      };
    };

    systemd.user.services.cutefox-rotate = {
      Unit.Description = "Rotate the Firefox wallpaper and colors";
      Service = {
        Type = "oneshot";
        ExecStart = "${lib.getExe rotate}";
      };
    };

    systemd.user.timers.cutefox-rotate = {
      Unit.Description = "Rotate the Firefox wallpaper every 5 minutes";
      Timer = {
        # OnActiveSec (not OnStartupSec) so it also fires right after a switch.
        OnActiveSec = "5s";
        OnUnitActiveSec = "5min";
      };
      Install.WantedBy = [ "timers.target" ];
    };
  };
}
