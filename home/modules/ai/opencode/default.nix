{ pkgs, config, ... }:
let
  baseSettings = builtins.fromJSON (builtins.readFile ./opencode.json);
in
{
  imports = [ ./remote.nix ];

  sops.secrets."opencode/telegram/token" = { };

  programs.opencode = {
    enable = true;
    settings = baseSettings;
    skills = ./skills;
    commands = ./commands;
    cli.theme.name = "catppuccin-macchiato";
  };

  # opencode.json references {file:./prompts/*.md} relative to
  # ~/.config/opencode/opencode.json, so the prompts directory must be
  # deployed alongside it. programs.opencode has no `prompts` option,
  # hence the explicit xdg.configFile entry.
  xdg.configFile."opencode/prompts" = {
    source = ./prompts;
    recursive = true;
  };

  # harness2 skill (skills/harness2 + commands/harness2.md, deployed above):
  # its experience library is mutable state the agent appends to, so it
  # can't live in the Nix store. Just make sure the directory exists.
  home.activation.opencodeHarness2 = config.lib.dag.entryAfter [ "writeBoundary" ] ''
    run mkdir -p "${config.xdg.dataHome}/opencode/harness2"
  '';
}
