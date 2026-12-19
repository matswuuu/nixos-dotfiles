{
  config,
  lib,
  pkgs,
  ...
}:
# Reverse SSH tunnel to a VDS, for exposing local services from behind CGNAT.
#
#   client ──HTTPS──▶ VDS (Caddy :443) ──▶ VDS 127.0.0.1:<remotePort>
#                                              ▲
#                       reverse SSH tunnel ────┘ (started from this machine)
#                                              │
#                 this machine <localHost>:<localPort> ◀── some service
#
# One ssh connection carries every entry of `forwards`. Any module can add
# its own entry, e.g.
#
#   services.reverse-tunnel.forwards.grafana = {
#     localPort = 3000;
#     remotePort = 3000;
#     domainFile = config.sops.secrets."grafana/domain".path;  # omit to keep it VDS-loopback only
#   };
#
# then rebuild and run `reverse-tunnel-setup` once to re-provision the VDS
# (tunnel user's allowed listeners, sshd drop-in, Caddy sites). Host and
# domains are given as files (e.g. sops secrets) and only read at runtime, so
# they stay out of the repo and the Nix store. Forwards without a domain are only reachable on the VDS loopback, e.g. via
#   ssh -J root@vds -p <remotePort> user@127.0.0.1
# unless `public = true`, which binds them on 0.0.0.0 as a plain TCP port.
let
  cfg = config.services.reverse-tunnel;
  forwards = lib.attrValues cfg.forwards;

  forwardModule =
    { name, ... }:
    {
      options = {
        name = lib.mkOption {
          type = lib.types.strMatching "[a-z0-9][a-z0-9_-]*";
          default = name;
          description = "Forward name (Caddy site file name on the VDS).";
        };
        localHost = lib.mkOption {
          type = lib.types.str;
          default = "127.0.0.1";
          description = "Host the forwarded connections go to, as seen from this machine.";
        };
        localPort = lib.mkOption {
          type = lib.types.port;
          description = "Port of the local service.";
        };
        remotePort = lib.mkOption {
          type = lib.types.port;
          description = "Port bound on the VDS loopback.";
        };
        domainFile = lib.mkOption {
          type = lib.types.nullOr lib.types.str;
          default = null;
          example = lib.literalExpression ''config.sops.secrets."app/domain".path'';
          description = "File holding the public domain Caddy serves this forward on; null keeps it loopback-only.";
        };
        public = lib.mkOption {
          type = lib.types.bool;
          default = false;
          description = ''
            Bind the port on all VDS interfaces (0.0.0.0) instead of loopback
            and open it in the VDS firewall: a raw public TCP port, for
            protocols Caddy can't front (e.g. Syncthing). Excludes domainFile.
          '';
        };
      };
    };

  setup = pkgs.writeShellApplication {
    name = "reverse-tunnel-setup";
    runtimeInputs = [ pkgs.openssh ];
    text = ''
      admin="${
        if cfg.adminSshFile != null then
          "$(< ${lib.escapeShellArg cfg.adminSshFile})"
        else
          "root@$(< ${lib.escapeShellArg cfg.hostFile})"
      }"
      if [[ ! -f ${cfg.keyFile} ]]; then
        echo "==> Generating ${cfg.keyFile}"
        ssh-keygen -q -t ed25519 -N "" -C "reverse-tunnel@$(hostname)" -f ${cfg.keyFile}
      fi
      echo "==> Provisioning $admin"
      # ssh joins its args into one string for the remote shell, so
      # quote every argument for it explicitly.
      args=(
        --user ${lib.escapeShellArg cfg.user}
        --pubkey "$(cat ${cfg.keyFile}.pub)"
        ${lib.concatMapStringsSep " " (
          f:
          "--forward "
          + lib.escapeShellArg "${f.name}:${toString f.remotePort}"
          + lib.optionalString (f.domainFile != null) '':"$(< ${lib.escapeShellArg f.domainFile})"''
          + lib.optionalString f.public " --public ${lib.escapeShellArg f.name}"
        ) forwards}
        "$@"
      )
      # Upload to a temp file instead of `bash -s`: package managers
      # read stdin and would swallow the rest of a piped script.
      # shellcheck disable=SC2016
      inner='f=$(mktemp) && cat >"$f" && bash "$f" "$@" </dev/null; rc=$?; rm -f "$f"; exit $rc'
      ssh -p ${toString cfg.sshPort} "$admin" \
        "sh -c $(printf '%q' "$inner") sh $(printf '%q ' "''${args[@]}")" < ${./vds-setup.sh}
      echo "==> Restarting reverse-tunnel"
      systemctl --user restart reverse-tunnel.service || true
    '';
  };
in
{
  options.services.reverse-tunnel = {
    enable = lib.mkEnableOption "reverse SSH tunnel to a VDS carrying `forwards`";

    hostFile = lib.mkOption {
      type = lib.types.str;
      example = lib.literalExpression ''config.sops.secrets."vds/host".path'';
      description = "File holding the VDS hostname or IP (read at runtime).";
    };
    user = lib.mkOption {
      type = lib.types.str;
      default = "tunnel";
      description = "SSH user on the VDS (a dedicated, shell-less one created by the setup).";
    };
    sshPort = lib.mkOption {
      type = lib.types.port;
      default = 22;
    };
    adminSshFile = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      example = lib.literalExpression ''config.sops.secrets."vds/admin_ssh".path'';
      description = "File holding the SSH destination with root access, used only by `reverse-tunnel-setup`; null means root@<host from hostFile>.";
    };
    keyFile = lib.mkOption {
      type = lib.types.str;
      default = "${config.home.homeDirectory}/.ssh/reverse-tunnel";
      description = "Passphrase-less private key of the tunnel (generated by `reverse-tunnel-setup`).";
    };

    forwards = lib.mkOption {
      type = lib.types.attrsOf (lib.types.submodule forwardModule);
      default = { };
      description = "Services to forward from this machine to the VDS loopback.";
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = forwards != [ ];
        message = "services.reverse-tunnel: no forwards configured.";
      }
      {
        assertion = lib.allUnique (map (f: f.remotePort) forwards);
        message = "services.reverse-tunnel.forwards: remotePort values must be unique.";
      }
      {
        assertion = lib.allUnique (lib.filter (d: d != null) (map (f: f.domainFile) forwards));
        message = "services.reverse-tunnel.forwards: domainFile values must be unique.";
      }
      {
        assertion = lib.all (f: !(f.public && f.domainFile != null)) forwards;
        message = "services.reverse-tunnel.forwards: `public` and `domainFile` are mutually exclusive.";
      }
    ];

    # Extra args go to vds-setup.sh, e.g.
    #   reverse-tunnel-setup --email me@example.com --basic-auth opencode:user:pass
    home.packages = [ setup ];

    # Plain ssh -R instead of autossh: ServerAlive* detects dead links and
    # systemd restarts the process. Uses a dedicated passphrase-less key
    # (not the Bitwarden agent) so it can run unattended, and ignores
    # ~/.ssh/config to stay independent of interactive settings.
    systemd.user.services.reverse-tunnel = {
      Unit = {
        Description = "Reverse SSH tunnel to the VDS (${lib.concatMapStringsSep ", " (f: f.name) forwards})";
        After = [
          "network-online.target"
          "sops-nix.service"
        ];
      };
      Service = {
        # Wrapped in a script so the host is read from hostFile at start.
        ExecStart = toString (
          pkgs.writeShellScript "reverse-tunnel" (
            "exec "
            + lib.concatStringsSep " " (
              [
                "${lib.getExe pkgs.openssh}"
                "-N -T -F /dev/null"
                "-i ${cfg.keyFile} -o IdentitiesOnly=yes -o IdentityAgent=none"
                "-o UserKnownHostsFile=${cfg.keyFile}_known_hosts -o StrictHostKeyChecking=accept-new"
                "-o ExitOnForwardFailure=yes -o ServerAliveInterval=15 -o ServerAliveCountMax=3"
              ]
              ++ map (
                f:
                "-R ${if f.public then "0.0.0.0" else "127.0.0.1"}:${toString f.remotePort}:${f.localHost}:${toString f.localPort}"
              ) forwards
              ++ [
                "-p ${toString cfg.sshPort}"
                "${lib.escapeShellArg cfg.user}@\"$(< ${lib.escapeShellArg cfg.hostFile})\""
              ]
            )
          )
        );
        Restart = "always";
        RestartSec = 10;
      };
      Install.WantedBy = [ "default.target" ];
    };
  };
}
