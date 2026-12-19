{
  config,
  lib,
  pkgs,
  ...
}:
# Remote access to OpenCode from behind CGNAT, via the generic reverse
# tunnel (home/modules/reverse-tunnel):
#
#   browser ──HTTPS──▶ VDS (Caddy, <domain>) ══ reverse-tunnel ══▶ 127.0.0.1:<port>
#
# The Caddy site and the tunnel's allowed listener on the VDS come from
# ~/infra (ansible group_vars/reverse_tunnel: forward "opencode").
#
# The TUI starts its own server on a random port, so a separate
# `opencode serve` on a fixed port is run as a user service. It is protected
# by OpenCode's own HTTP basic auth (user "opencode", password from sops),
# and it only listens on loopback here; on the VDS it is bound on docker0
# for Caddy only.
let
  cfg = config.services.opencode-remote;
in
{
  options.services.opencode-remote = {
    enable = lib.mkEnableOption "fixed-port OpenCode server exposed through services.reverse-tunnel";

    port = lib.mkOption {
      type = lib.types.port;
      default = 4096;
      description = "Local port `opencode serve` listens on (127.0.0.1 only).";
    };

    remotePort = lib.mkOption {
      type = lib.types.port;
      default = 4096;
      description = "Port bound on the VDS (docker0); Caddy proxies to it. Must match ~/infra.";
    };

    workdir = lib.mkOption {
      type = lib.types.str;
      default = config.home.homeDirectory;
      description = "Working directory of the server (default project root).";
    };

    domainFile = lib.mkOption {
      type = lib.types.str;
      default = config.sops.secrets."opencode/domain".path;
      defaultText = lib.literalExpression ''config.sops.secrets."opencode/domain".path'';
      description = "File holding the public domain Caddy serves OpenCode on (set in ~/infra), used as the allowed CORS origin; read at runtime.";
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = config.services.reverse-tunnel.enable;
        message = "services.opencode-remote needs services.reverse-tunnel.enable (and its host).";
      }
    ];

    sops.secrets."opencode/server/password" = { };

    services.reverse-tunnel.forwards.opencode = {
      localPort = cfg.port;
      inherit (cfg) remotePort;
      expose = "caddy";
    };

    systemd.user.services.opencode-server = {
      Unit.Description = "OpenCode server on 127.0.0.1:${toString cfg.port}";
      Service = {
        WorkingDirectory = cfg.workdir;
        ExecStart = toString (
          # Fail (and let Restart= retry) instead of starting with an empty
          # password: OpenCode would silently generate a random one, and the
          # CORS origin would be just "https://".
          pkgs.writeShellScript "opencode-server" ''
            set -euo pipefail
            OPENCODE_SERVER_PASSWORD="$(< ${config.sops.secrets."opencode/server/password".path})"
            domain="$(< ${lib.escapeShellArg cfg.domainFile})"
            [[ -n "$OPENCODE_SERVER_PASSWORD" && -n "$domain" ]] || { echo "opencode-server: empty secret" >&2; exit 1; }
            export OPENCODE_SERVER_PASSWORD
            exec ${lib.getExe config.programs.opencode.package} serve \
              --hostname 127.0.0.1 --port ${toString cfg.port} \
              --cors "https://$domain"
          ''
        );
        Restart = "on-failure";
        RestartSec = 5;
      };
      Unit.After = [ "sops-nix.service" ];
      Unit.Requires = [ "sops-nix.service" ];
      # Keep retrying until sops-nix has decrypted the secrets.
      Unit.StartLimitIntervalSec = 0;
      Install.WantedBy = [ "default.target" ];
    };
  };
}
