{
  programs.fish = {
    enable = true;
    interactiveShellInit = ''
      set fish_greeting
    '';
    shellAliases = {
      rm = "trash-put"; # move files to trash instead of deleting
    };
  };
}
