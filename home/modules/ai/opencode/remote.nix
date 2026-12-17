{
  config,
  lib,
  pkgs,
  ...
}:
# Remote access to OpenCode from behind CGNAT, via the generic reverse
# tunnel (home/modules/reverse-tunnel):
#
#   browser ──HTTPS──▶ VDS (Caddy, <domain from domainFile>) ══ reverse-tunnel ══▶ 127.0.0.1:<port>
#
# The TUI starts its own server on a random port, so a separate
# `opencode serve` on a fixed port is run as a user service. It is protected
# by OpenCode's own HTTP basic auth (user "opencode", password from sops),
# and it only listens on loopback both here and on the VDS.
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
      description = "Port bound on the VDS loopback; Caddy proxies to it.";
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
      description = "File holding the public domain Caddy serves OpenCode on (also the allowed CORS origin); read at runtime.";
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
      inherit (cfg) remotePort domainFile;
    };

    systemd.user.services.opencode-server = {
      Unit.Description = "OpenCode server on 127.0.0.1:${toString cfg.port}";
      Service = {
        WorkingDirectory = cfg.workdir;
        ExecStart = toString (
          pkgs.writeShellScript "opencode-server" ''
            OPENCODE_SERVER_PASSWORD="$(cat ${config.sops.secrets."opencode/server/password".path})"
            export OPENCODE_SERVER_PASSWORD
            exec ${lib.getExe config.programs.opencode.package} serve \
              --hostname 127.0.0.1 --port ${toString cfg.port} \
              --cors "https://$(< ${lib.escapeShellArg cfg.domainFile})"
          ''
        );
        Restart = "on-failure";
        RestartSec = 5;
      };
      Unit.After = [ "sops-nix.service" ];
      Install.WantedBy = [ "default.target" ];
    };
  };
}
