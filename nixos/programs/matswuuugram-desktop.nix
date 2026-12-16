{
  config,
  lib,
  inputs,
  ...
}:
{
  # Before programs.ccache's overlay, which wraps the package it defines.
  nixpkgs.overlays = lib.mkBefore [ inputs.matswuuugram-desktop.overlays.default ];

  # Keeps compiled objects between Nix builds of matswuuugram-desktop, so a
  # rebuild after a small source change mostly hits the cache.
  # `nix-ccache --show-stats` reports the hit rate.
  programs.ccache = {
    enable = true;
    packageNames = [ "matswuuugram-desktop" ];
  };
  nix.settings.extra-sandbox-paths = [ config.programs.ccache.cacheDir ];
}
