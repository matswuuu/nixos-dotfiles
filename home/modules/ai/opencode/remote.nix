{
  config,
  lib,
  pkgs,
  ...
}:
# Remote access to OpenCode from behind CGNAT.
#
#   browser ──HTTPS──▶ VDS (Caddy :443) ──▶ VDS 127.0.0.1:<remotePort>
#                                              ▲
#                       reverse SSH tunnel ────┘ (started from this machine)
#                                              │
#                      this machine 127.0.0.1:<port> ◀── opencode serve
#
# The TUI starts its own server on a random port, so a separate
# `opencode serve` on a fixed port is run as a user service. It is protected
# by OpenCode's own HTTP basic auth (user "opencode", password from sops),
# and it only listens on loopback both here and on the VDS.
let
  cfg = config.services.opencode-remote;
  keyFile = "${config.home.homeDirectory}/.ssh/opencode-tunnel";
  knownHosts = "${config.home.homeDirectory}/.ssh/opencode-tunnel_known_hosts";
in
{
  options.services.opencode-remote = {
    enable = lib.mkEnableOption "fixed-port OpenCode server + reverse SSH tunnel to a VDS";

    port = lib.mkOption {
      type = lib.types.port;
      default = 4096;
      description = "Local port `opencode serve` listens on (127.0.0.1 only).";
    };

    workdir = lib.mkOption {
      type = lib.types.str;
      default = config.home.homeDirectory;
      description = "Working directory of the server (default project root).";
    };

    domain = lib.mkOption {
      type = lib.types.str;
      default = cfg.tunnel.host;
      defaultText = lib.literalExpression "config.services.opencode-remote.tunnel.host";
      description = "Public domain Caddy serves OpenCode on (also the allowed CORS origin).";
    };

    tunnel = {
      adminSsh = lib.mkOption {
        type = lib.types.str;
        default = "root@${cfg.tunnel.host}";
        defaultText = lib.literalExpression ''"root@''${tunnel.host}"'';
        description = "SSH destination with root access, used only by `opencode-vds-setup`.";
      };
      host = lib.mkOption {
        type = lib.types.str;
        example = "vds.example.com";
        description = "VDS hostname or IP.";
      };
      user = lib.mkOption {
        type = lib.types.str;
        default = "tunnel";
        description = "SSH user on the VDS (ideally a dedicated, shell-less one).";
      };
      sshPort = lib.mkOption {
        type = lib.types.port;
        default = 22;
      };
      remotePort = lib.mkOption {
        type = lib.types.port;
        default = 4096;
        description = "Port bound on the VDS loopback; Caddy proxies to it.";
      };
    };

    # Shell access: the same tunnel also forwards VDS 127.0.0.1:<remotePort>
    # to this machine's sshd. It is NOT exposed publicly on the VDS; reach it
    # by jumping through a VDS account that may open local forwards:
    #   ssh -J root@vds -p 2222 matswuuu@127.0.0.1
    shell = {
      enable = lib.mkEnableOption "reverse forward of this machine's sshd to the VDS loopback";
      localPort = lib.mkOption {
        type = lib.types.port;
        default = 22;
        description = "Port of the local sshd.";
      };
      remotePort = lib.mkOption {
        type = lib.types.port;
        default = 2222;
        description = "Port bound on the VDS loopback for the local sshd.";
      };
    };
  };

  config = lib.mkIf cfg.enable {
    sops.secrets."opencode/server/password" = { };

    # One-shot VDS provisioning: generates the tunnel key if missing, then
    # runs vds-setup.sh on the VDS as root over ssh (interactive, so the
    # Bitwarden agent / ~/.ssh/config apply). Extra args are passed through,
    # e.g. `opencode-vds-setup --email me@example.com --basic-auth u:p`.
    home.packages = [
      (pkgs.writeShellApplication {
        name = "opencode-vds-setup";
        runtimeInputs = [ pkgs.openssh ];
        text = ''
          if [[ ! -f ${keyFile} ]]; then
            echo "==> Generating ${keyFile}"
            ssh-keygen -q -t ed25519 -N "" -C "opencode-tunnel@$(hostname)" -f ${keyFile}
          fi
          echo "==> Provisioning ${cfg.tunnel.adminSsh} (domain ${cfg.domain})"
          # ssh joins its args into one string for the remote shell, so
          # quote every argument for it explicitly.
          args=(
            --domain ${lib.escapeShellArg cfg.domain}
            --port ${toString cfg.tunnel.remotePort}
            --user ${lib.escapeShellArg cfg.tunnel.user}
            --pubkey "$(cat ${keyFile}.pub)"
            ${lib.optionalString cfg.shell.enable "--shell-port ${toString cfg.shell.remotePort}"}
            "$@"
          )
          # Upload to a temp file instead of `bash -s`: package managers
          # read stdin and would swallow the rest of a piped script.
          # shellcheck disable=SC2016
          inner='f=$(mktemp) && cat >"$f" && bash "$f" "$@" </dev/null; rc=$?; rm -f "$f"; exit $rc'
          ssh -p ${toString cfg.tunnel.sshPort} ${lib.escapeShellArg cfg.tunnel.adminSsh} \
            "sh -c $(printf '%q' "$inner") sh $(printf '%q ' "''${args[@]}")" < ${./vds-setup.sh}
          echo "==> Restarting opencode-tunnel"
          systemctl --user restart opencode-tunnel.service || true
        '';
      })
    ];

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
              --cors https://${cfg.domain}
          ''
        );
        Restart = "on-failure";
        RestartSec = 5;
      };
      Unit.After = [ "sops-nix.service" ];
      Install.WantedBy = [ "default.target" ];
    };

    # Plain ssh -R instead of autossh: ServerAlive* detects dead links and
    # systemd restarts the process. Uses a dedicated passphrase-less key
    # (not the Bitwarden agent) so it can run unattended, and ignores
    # ~/.ssh/config to stay independent of interactive settings.
    systemd.user.services.opencode-tunnel = {
      Unit = {
        Description = "Reverse SSH tunnel: ${cfg.tunnel.host}:${toString cfg.tunnel.remotePort} -> 127.0.0.1:${toString cfg.port}";
        After = [ "opencode-server.service" ];
        Wants = [ "opencode-server.service" ];
      };
      Service = {
        ExecStart = lib.concatStringsSep " " [
          "${lib.getExe pkgs.openssh}"
          "-N -T -F /dev/null"
          "-i ${keyFile} -o IdentitiesOnly=yes -o IdentityAgent=none"
          "-o UserKnownHostsFile=${knownHosts} -o StrictHostKeyChecking=accept-new"
          "-o ExitOnForwardFailure=yes -o ServerAliveInterval=15 -o ServerAliveCountMax=3"
          "-R 127.0.0.1:${toString cfg.tunnel.remotePort}:127.0.0.1:${toString cfg.port}"
          (lib.optionalString cfg.shell.enable "-R 127.0.0.1:${toString cfg.shell.remotePort}:127.0.0.1:${toString cfg.shell.localPort}")
          "-p ${toString cfg.tunnel.sshPort} ${cfg.tunnel.user}@${cfg.tunnel.host}"
        ];
        Restart = "always";
        RestartSec = 10;
      };
      Install.WantedBy = [ "default.target" ];
    };
  };
}
