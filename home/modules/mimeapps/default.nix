{ ... }:

# Home Manager owns ~/.config/mimeapps.list once xdg.mimeApps is enabled
# (e.g. by the openidea module), so handlers apps used to register at
# runtime must be declared here instead.
{
  xdg.mimeApps = {
    enable = true;

    defaultApplications = {
      "x-scheme-handler/discord" = "vesktop.desktop";
      "x-scheme-handler/tg" = "io.github.kukuruzka165.materialgram.desktop";
      "x-scheme-handler/tonsite" = "io.github.kukuruzka165.materialgram.desktop";
      "x-scheme-handler/ton" = "io.github.kukuruzka165.materialgram.desktop";
      "text/html" = "google-chrome.desktop";
      "x-scheme-handler/http" = "google-chrome.desktop";
      "x-scheme-handler/https" = "google-chrome.desktop";
      "x-scheme-handler/about" = "google-chrome.desktop";
      "x-scheme-handler/unknown" = "google-chrome.desktop";
      "x-scheme-handler/jetbrains" = "jetbrainsd.desktop";
      "x-scheme-handler/insomnia" = "insomnia.desktop";
      "x-scheme-handler/bitwarden" = "bitwarden.desktop";
      "x-scheme-handler/claude-cli" = "claude-code-url-handler.desktop";
    };

    associations.added = {
      "x-scheme-handler/tg" = [
        "org.telegram.desktop.desktop"
        "io.github.kukuruzka165.materialgram.desktop"
      ];
      "x-scheme-handler/tonsite" = [
        "org.telegram.desktop.desktop"
        "io.github.kukuruzka165.materialgram.desktop"
      ];
      "x-scheme-handler/ton" = [
        "org.telegram.desktop.desktop"
        "io.github.kukuruzka165.materialgram.desktop"
      ];
    };
  };
}
