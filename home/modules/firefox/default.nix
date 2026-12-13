{ pkgs, ... }:

let
  # Extensions are pulled straight from addons.mozilla.org via enterprise
  # policy, so they stay auto-updated without needing a NUR flake input.
  extension = id: slug: {
    name = id;
    value = {
      install_url = "https://addons.mozilla.org/firefox/downloads/latest/${slug}/latest.xpi";
      installation_mode = "force_installed";
      private_browsing = true;
    };
  };

  lock = value: {
    Value = value;
    Status = "locked";
  };
in
{
  # Tridactyl: Vim-style keyboard control. The native messenger lets it
  # read this rc file, so the config stays declarative.
  xdg.configFile."tridactyl/tridactylrc".text = ''
    " Drop settings changed at runtime; this file is the source of truth.
    sanitise tridactyllocal tridactylsync

    colourscheme dark
    set modeindicator true
    set smoothscroll true
    set hintchars asdfghjkl
    set searchengine duckduckgo

    " Tab management (J/K switch tabs by default)
    bind gJ tabmove -1
    bind gK tabmove +1
    bind gp pin
    bind gm mute toggle

    " Vim-style find on page
    bind / fillcmdline find
    bind ? fillcmdline find -?
    bind n findnext 1
    bind N findnext -1
    bind ,<Space> nohlsearch
  '';

  programs.firefox = {
    enable = true;

    nativeMessagingHosts = [ pkgs.tridactyl-native ];

    policies = {
      DisableTelemetry = true;
      DisableFirefoxStudies = true;
      DisablePocket = true;
      DisableFeedbackCommands = true;
      # Needed for Sync: sign-in uses a Mozilla account, but the data goes
      # to the self-hosted server below (identity.sync.tokenserver.uri).
      DisableFirefoxAccounts = false;
      DisableFormHistory = true;
      DontCheckDefaultBrowser = true;
      NoDefaultBookmarks = true;
      OfferToSaveLogins = false;
      PasswordManagerEnabled = false; # Bitwarden handles this
      AutofillAddressEnabled = false;
      AutofillCreditCardEnabled = false;
      HttpsOnlyMode = "force_enabled";
      SearchSuggestEnabled = false;
      FirefoxSuggest = {
        WebSuggestions = false;
        SponsoredSuggestions = false;
        ImproveSuggest = false;
        Locked = true;
      };
      FirefoxHome = {
        Search = true;
        TopSites = false;
        SponsoredTopSites = false;
        Highlights = false;
        Pocket = false;
        SponsoredPocket = false;
        Snippets = false;
        Locked = true;
      };
      UserMessaging = {
        ExtensionRecommendations = false;
        FeatureRecommendations = false;
        UrlbarInterventions = false;
        SkipOnboarding = true;
        MoreFromMozilla = false;
        FirefoxLabs = false;
        Locked = true;
      };
      EnableTrackingProtection = {
        Value = true;
        Locked = true;
        Cryptomining = true;
        Fingerprinting = true;
        EmailTracking = true;
      };
      GenerativeAI = {
        Enabled = false;
        Locked = true;
      };

      ExtensionSettings = builtins.listToAttrs [
        (extension "uBlock0@raymondhill.net" "ublock-origin")
        (extension "{446900e4-71c2-419f-a6a7-df9c091e268b}" "bitwarden-password-manager")
        (extension "sponsorBlocker@ajay.app" "sponsorblock")
        (extension "tridactyl.vim@cmcaine.co.uk" "tridactyl-vim")
      ];

      Preferences = {
        # Vertical tabs: collapsed to icons, expanded with titles on hover.
        "sidebar.revamp" = lock true;
        "sidebar.verticalTabs" = lock true;
        "sidebar.visibility" = lock "expand-on-hover";
        "sidebar.main.tools" = lock "";
      };
    };

    profiles.default = {
      id = 0;
      isDefault = true;

      # catppuccin (autoEnable) themes Firefox via extension settings.
      extensions.force = true;

      search = {
        force = true;
        default = "ddg";
        privateDefault = "ddg";
      };

      settings = {
        # Start clean, no sponsored/new-tab noise.
        "browser.startup.page" = 3; # restore previous session
        "browser.newtabpage.activity-stream.showSponsored" = false;
        "browser.newtabpage.activity-stream.showSponsoredTopSites" = false;
        "browser.newtabpage.activity-stream.feeds.telemetry" = false;
        "browser.newtabpage.activity-stream.telemetry" = false;
        "browser.aboutConfig.showWarning" = false;

        # Tracking protection: strict mode + partitioning.
        "browser.contentblocking.category" = "strict";
        "privacy.trackingprotection.enabled" = true;
        "privacy.trackingprotection.socialtracking.enabled" = true;
        "privacy.fingerprintingProtection" = true;
        "privacy.query_stripping.enabled" = true;
        "privacy.query_stripping.enabled.pbmode" = true;
        "privacy.globalprivacycontrol.enabled" = true;
        "privacy.donottrackheader.enabled" = true;
        "network.cookie.cookieBehavior" = 5; # total cookie protection

        # Telemetry / reporting.
        "datareporting.healthreport.uploadEnabled" = false;
        "datareporting.policy.dataSubmissionEnabled" = false;
        "toolkit.telemetry.enabled" = false;
        "toolkit.telemetry.unified" = false;
        "toolkit.telemetry.archive.enabled" = false;
        "toolkit.telemetry.server" = "data:,";
        "app.shield.optoutstudies.enabled" = false;
        "app.normandy.enabled" = false;
        "browser.ping-centre.telemetry" = false;
        "browser.tabs.crashReporting.sendReport" = false;
        "breakpad.reportURL" = "";
        "browser.discovery.enabled" = false;

        # Leak reduction.
        "network.prefetch-next" = false;
        "network.dns.disablePrefetch" = true;
        "network.predictor.enabled" = false;
        "network.http.speculative-parallel-limit" = 0;
        "browser.urlbar.speculativeConnect.enabled" = false;
        "browser.places.speculativeConnect.enabled" = false;
        "network.http.referer.XOriginTrimmingPolicy" = 2;
        "media.peerconnection.ice.default_address_only" = true;
        "media.peerconnection.ice.proxy_only_if_behind_proxy" = true;
        "geo.enabled" = false;
        "beacon.enabled" = false;
        "browser.safebrowsing.downloads.remote.enabled" = false;
        "dom.security.https_only_mode" = true;
        "security.ssl.require_safe_negotiation" = true;
        "security.tls.enable_0rtt_data" = false;

        # Address bar: no remote suggestions.
        "browser.search.suggest.enabled" = false;
        "browser.urlbar.suggest.searches" = false;
        "browser.urlbar.suggest.quicksuggest.sponsored" = false;
        "browser.urlbar.suggest.quicksuggest.nonsponsored" = false;
        "browser.urlbar.trending.featureGate" = false;
        "browser.formfill.enable" = false;
        "signon.rememberSignons" = false;
        "extensions.formautofill.addresses.enabled" = false;
        "extensions.formautofill.creditCards.enabled" = false;

        # Vertical tabs (also locked via policy above).
        "sidebar.revamp" = true;
        "sidebar.verticalTabs" = true;
        "sidebar.visibility" = "expand-on-hover";
        "browser.toolbars.bookmarks.visibility" = "never";

        # Keyboard-only use: let Tridactyl run on addons.mozilla.org too,
        # and make Ctrl+Tab cycle tabs in most-recently-used order.
        "extensions.webextensions.restrictedDomains" = "";
        "privacy.resistFingerprinting.block_mozAddonManager" = true;
        "browser.ctrlTab.sortByRecentlyUsed" = true;

        "identity.sync.tokenserver.uri" = "https://firefox.matswuuu.dev/1.0/sync/1.5";
        "services.sync.engine.history" = true;
        "services.sync.engine.bookmarks" = false;
        "services.sync.engine.tabs" = false;
        "services.sync.engine.passwords" = false;
        "services.sync.engine.addresses" = false;
        "services.sync.engine.creditcards" = false;
        "services.sync.engine.prefs" = false;
        "services.sync.engine.addons" = false;
        # Don't let the first sign-in offer to turn the others back on.
        "services.sync.declinedEngines" = "bookmarks,tabs,passwords,addresses,creditcards,prefs,addons";
      };
    };
  };
}
