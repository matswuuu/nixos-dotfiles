{ pkgs, username, ... }:

{
  imports = [
    ./packages.nix
    ./cursor.nix
    ./modules/alacritty/default.nix
    ./modules/bar/default.nix
    ./modules/screenshot/default.nix
    ./modules/cliphist/default.nix
    ./modules/clipman/default.nix
    ./modules/kdeconnect/default.nix
    ./modules/fastfetch/default.nix
    ./modules/fish/default.nix
    ./modules/eza/default.nix
    ./modules/starship/default.nix
    ./modules/git/default.nix
    ./modules/ssh/default.nix
    ./modules/wofi/default.nix
    ./modules/java/default.nix
    ./modules/gradle/default.nix
    ./modules/kitty/default.nix
    ./modules/lazydocker/default.nix
    ./modules/btop/default.nix
    ./modules/udiskie/default.nix
    ./modules/yazi/default.nix
    ./modules/niri/default.nix
    ./modules/python/default.nix
    ./modules/theme/gtk.nix
    ./modules/theme/qt.nix
    ./modules/theme/catppuccin.nix
    ./modules/sops/default.nix
    ./modules/android/default.nix
    ./modules/notification-light/default.nix
    ./modules/obsidian/default.nix
    ./modules/ai/opencode/default.nix
    ./modules/anki/default.nix
    ./modules/nixcord/default.nix
    ./modules/openidea/default.nix
    ./modules/mimeapps/default.nix
    ./modules/vaultwarden-backup/default.nix
    ./modules/firefox/default.nix
    ./modules/telegram/default.nix
  ];

  home = {
    inherit username;
    homeDirectory = "/home/${username}";
    stateVersion = "26.11";
  };
}
