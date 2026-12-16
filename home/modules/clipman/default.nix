{ pkgs, ... }:

let
  clipman = pkgs.callPackage ../../../pkgs/clipman-linux { };
in
{
  # Clipman for Linux, connected to the self-hosted Clipman Server at
  # https://clipboard.matswuuu.dev
  #
  # The server profile (~/.clipman/config.toml) holds the server token and is
  # encrypted by the client for this user, so it can't be written declaratively.
  # On first launch enter:
  #   Server address: https://clipboard.matswuuu.dev
  #   Server token:   (from the server's .clpconf, or import that file)
  #   History password + device name
  home.packages = [ clipman ];
}
