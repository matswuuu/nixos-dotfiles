{
  config,
  lib,
  pkgs,
  ...
}:
# Reverse SSH tunnel to a VDS, for exposing local services from behind CGNAT.
#
#   client ──HTTPS──▶ VDS (Caddy :443) ──▶ VDS <bind>:<remotePort>
#                                              ▲
#                       reverse SSH tunnel ────┘ (started from this machine)
#                                              │
#                 this machine <localHost>:<localPort> ◀── some service
#
# Only the client side lives here. The VDS side (tunnel user, its allowed
# listeners, sshd, Caddy sites, firewall) is managed by Ansible in ~/infra
# (role reverse_tunnel, group_vars/reverse_tunnel/main.yml). Its forward list
# must match this one: same remote ports, same `expose`.
#
# One ssh connection carries every entry of `forwards`. Any module can add
# its own entry, e.g.
#
#   services.reverse-tunnel.forwards.grafana = {
#     localPort = 3000;
#     remotePort = 3000;
#     expose = "caddy";  # + the domain in ~/infra group_vars/reverse_tunnel
#   };
#
# The VDS host is given as a file (a sops secret) and only read at runtime,
# so it stays out of the repo and the Nix store.
let
  cfg = config.services.reverse-tunnel;
  forwards = lib.attrValues cfg.forwards;

  bindOf =
    f:
    {
      loopback = "127.0.0.1";
      caddy = cfg.dockerHost;
      public = "0.0.0.0";
    }
    .${f.expose};

  # ProxyCommand that connects to the VDS through the interface holding the
  # main table's default route, bound with SO_BINDTODEVICE (allowed
  # unprivileged since Linux 5.7). That keeps the tunnel off a full-device
  # VPN TUN (sing-box auto_route + strict_route): its ip rules send every
  # locally generated socket, whatever its source address, to the TUN, and
  # only a device-bound socket escapes. Through the proxy the long-lived ssh
  # connection stalled every few minutes ("server not responding"). With no
  # default route in main, it connects unbound, i.e. as plain ssh would.
  connect = pkgs.writeShellScript "reverse-tunnel-connect" ''
    dev=$(${lib.getExe' pkgs.iproute2 "ip"} -4 route show table main default \
      | ${lib.getExe pkgs.gawk} '{ for (i = 1; i < NF; i++) if ($i == "dev") { print $(i + 1); exit } }')
    exec ${lib.getExe pkgs.socat} - "TCP4:$1:$2''${dev:+,so-bindtodevice=$dev}"
  '';

  forwardModule =
    { name, ... }:
    {
      options = {
        name = lib.mkOption {
          type = lib.types.strMatching "[a-z0-9][a-z0-9_-]*";
          default = name;
          description = "Forward name (the `name` of the matching entry in ~/infra).";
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
          description = "Port bound on the VDS.";
        };
        expose = lib.mkOption {
          type = lib.types.enum [
            "loopback"
            "caddy"
            "public"
          ];
          default = "loopback";
          description = ''
            Where the port is bound on the VDS:
              loopback  127.0.0.1, reachable only through the VDS (ssh -J)
              caddy     dockerHost, Caddy (in Docker) serves it on a domain
              public    0.0.0.0, a raw public TCP port (e.g. Syncthing)
          '';
        };
      };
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
      description = "SSH user on the VDS (reverse_tunnel_user in ~/infra).";
    };
    sshPort = lib.mkOption {
      type = lib.types.port;
      default = 22;
    };
    keyFile = lib.mkOption {
      type = lib.types.str;
      default = "${config.home.homeDirectory}/.ssh/reverse-tunnel";
      description = ''
        Passphrase-less private key of the tunnel, generated on activation if
        missing. Its public key goes into reverse_tunnel_keys in ~/infra.
      '';
    };
    dockerHost = lib.mkOption {
      type = lib.types.str;
      default = "172.17.0.1";
      description = "docker0 address on the VDS (reverse_tunnel_docker_host in ~/infra); `caddy` forwards bind here.";
    };
    bypassVpn = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = ''
        Connect through the physical interface with the main routing table's
        default route (SO_BINDTODEVICE), bypassing a VPN TUN that captures all
        traffic. IPv4 only.
      '';
    };

    forwards = lib.mkOption {
      type = lib.types.attrsOf (lib.types.submodule forwardModule);
      default = { };
      description = "Services to forward from this machine to the VDS.";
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
        assertion = lib.all (f: f.remotePort != cfg.sshPort) forwards;
        message = "services.reverse-tunnel.forwards: a remotePort collides with the VDS sshd port.";
      }
    ];

    home.activation.reverseTunnelKey = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      if [[ ! -f ${lib.escapeShellArg cfg.keyFile} ]]; then
        run mkdir -p "$(dirname ${lib.escapeShellArg cfg.keyFile})"
        run ${lib.getExe' pkgs.openssh "ssh-keygen"} -q -t ed25519 -N "" \
          -C "reverse-tunnel@$(${lib.getExe' pkgs.hostname "hostname"})" -f ${lib.escapeShellArg cfg.keyFile}
        echo "reverse-tunnel: new key, add $(< ${lib.escapeShellArg "${cfg.keyFile}.pub"}) to reverse_tunnel_keys in ~/infra"
      fi
    '';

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
              ++ lib.optional cfg.bypassVpn "-o ${lib.escapeShellArg "ProxyCommand=${connect} %h %p"}"
              ++ map (
                f: "-R ${bindOf f}:${toString f.remotePort}:${f.localHost}:${toString f.localPort}"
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
