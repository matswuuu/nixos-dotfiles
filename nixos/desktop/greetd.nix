{ pkgs, username, ... }:

let
  niriSession = "${pkgs.niri}/bin/niri-session";
in
{
  services.greetd = {
    enable = true;
    settings = {
      initial_session = {
        command = niriSession;
        user = username;
      };
      default_session = {
        command = niriSession;
        user = username;
      };
    };
  };

  # Unlock gnome-keyring via PAM when logging in through greetd
  security.pam.services.greetd.enableGnomeKeyring = true;
}
