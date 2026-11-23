{
  # Home Manager fish is needed so eza/starship/catppuccin can hook into
  # the shell. System-wide fish (nixos/programs/fish) stays as is.
  programs.fish.enable = true;

  xdg.configFile = {
    "fish/functions/lzd-remote.fish".source = ./lzd-remote.fish;
    "fish/functions/dp.fish".source = ./dp.fish;
    "fish/functions/dpr.fish".source = ./dpr.fish;
  };
}
