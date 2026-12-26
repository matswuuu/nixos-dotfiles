{ pkgs, lib, config, ... }:
let
  baseSettings = builtins.fromJSON (builtins.readFile ./opencode.json);

  # Official Google Workspace remote MCP servers (one per product), all
  # sharing one OAuth client from sops. OpenCode resolves {file:...} at load
  # time, so the secrets never end up in the Nix store. Sign in to each
  # server once via /mcps (or `opencode mcp auth google-drive`, etc.).
  # https://developers.google.com/workspace/guides/configure-mcp-servers
  googleSecret = name: "{file:${config.sops.secrets."opencode/google/${name}".path}}";
  googleServers = lib.genAttrs [ "drive" "docs" "sheets" "slides" "calendar" ] (product: {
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
      # FreeLLMAPI router (docker compose in ~/freellmapi, 127.0.0.1:3001).
      # No apiKey here: store the unified key once with `/connect` ->
      # FreeLLMAPI, so it lives in OpenCode's credential store, not the Nix store.
      provider.freellmapi = {
        npm = "@ai-sdk/openai-compatible";
        name = "FreeLLMAPI";
        options.baseURL = "http://localhost:3001/v1";
        models = {
          auto = {
            name = "Auto (router picks)";
            limit = { context = 128000; output = 8192; };
          };
          fusion = {
            name = "Fusion (multi-model synthesis)";
            limit = { context = 128000; output = 8192; };
          };
        };
      };
    };
    skills = ./skills;
    commands = ./commands;
    # Global ~/.config/opencode/AGENTS.md. Skills only load on a description
    # match, so the korsai one is made mandatory here.
    context = ''
      ## Rust
      In every Rust project (any repo with a `Cargo.toml`), load the `korsai` skill and,
      after changing Rust code, run `korsai check . --format json` and work through its
      findings as that skill describes before reporting the task as done.
    '';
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
