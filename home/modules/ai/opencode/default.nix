{ pkgs, lib, config, ... }:
let
  baseSettings = builtins.fromJSON (builtins.readFile ./opencode.json);

  # Official Google Workspace remote MCP servers (one per product), all
  # sharing one OAuth client from sops. OpenCode resolves {file:...} at load
  # time, so the secrets never end up in the Nix store. Sign in to each
  # server once via /mcps (or `opencode mcp auth google-drive`, etc.).
  # https://developers.google.com/workspace/guides/configure-mcp-servers
  googleSecret = name: "{file:${config.sops.secrets."opencode/google/${name}".path}}";
  googleServers = lib.genAttrs [ "drive" "docs" "sheets" "slides" ] (product: {
    type = "remote";
    url = "https://${product}mcp.googleapis.com/mcp/v1";
    oauth = {
      client_id = googleSecret "client_id";
      client_secret = googleSecret "client_secret";
    };
  });
in
{
  imports = [ ./remote.nix ];

  sops.secrets = {
    "opencode/google/client_id" = { };
    "opencode/google/client_secret" = { };
  };

  programs.opencode = {
    enable = true;
    # V2 `mcp.servers` coexists with the legacy flat entries in opencode.json.
    settings = lib.recursiveUpdate baseSettings {
      mcp.servers = lib.mapAttrs' (n: v: lib.nameValuePair "google-${n}" v) googleServers;
    };
    skills = ./skills;
    commands = ./commands;
    # The CLI theme follows the cutefox wallpaper (../../firefox/cutefox).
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
