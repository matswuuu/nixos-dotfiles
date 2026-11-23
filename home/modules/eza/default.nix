{
  programs.eza = {
    enable = true;
    # Adds ls / ll / la / lt / lla aliases to fish.
    enableFishIntegration = true;
    icons = "auto";
    colors = "auto";
    git = true;
    extraOptions = [
      "--group-directories-first"
      "--header"
      "--time-style=long-iso"
    ];
  };

  home.shellAliases = {
    tree = "eza --tree";
  };
}
