{ lib, ... }:
{
  programs.starship = {
    enable = true;
    enableFishIntegration = true;
    # Colors come from the catppuccin palette (catppuccin.starship).
    settings = {
      add_newline = true;
      command_timeout = 1000;

      format = lib.concatStrings [
        "$username"
        "$hostname"
        "$directory"
        "$git_branch"
        "$git_state"
        "$git_status"
        "$nix_shell"
        "$java"
        "$kotlin"
        "$gradle"
        "$python"
        "$nodejs"
        "$rust"
        "$docker_context"
        "$cmd_duration"
        "$line_break"
        "$character"
      ];

      character = {
        success_symbol = "[❯](bold green)";
        error_symbol = "[❯](bold red)";
        vimcmd_symbol = "[❮](bold green)";
      };

      username = {
        show_always = false;
        format = "[$user]($style)@";
        style_user = "bold mauve";
      };

      hostname = {
        ssh_only = true;
        format = "[$hostname]($style) ";
        style = "bold lavender";
      };

      directory = {
        style = "bold blue";
        truncation_length = 4;
        truncate_to_repo = true;
        read_only = " 󰌾";
      };

      git_branch = {
        symbol = " ";
        style = "bold mauve";
      };

      git_status = {
        style = "bold peach";
      };

      nix_shell = {
        symbol = " ";
        format = "via [$symbol$state( \\($name\\))]($style) ";
        style = "bold sapphire";
      };

      cmd_duration = {
        min_time = 2000;
        format = "took [$duration]($style) ";
        style = "bold yellow";
      };

      java.symbol = " ";
      python.symbol = " ";
      nodejs.symbol = " ";
      rust.symbol = " ";
      docker_context.symbol = " ";
    };
  };
}
