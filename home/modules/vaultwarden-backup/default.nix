# Pulls Vaultwarden backups from the infra server into a Syncthing folder.
#
# Server side (~/infra/vaultwarden/backup.sh): a daily systemd timer writes
# /root/backups/vaultwarden/vaultwarden_backup_<ts>.tar.gz and keeps only
# RETENTION_DAYS (3) days. This module mirrors those archives locally (no
# --delete, so local history outlives the server's) and prunes them after
# `keepDays`.
#
# Connection details all come from sops (secrets.yaml):
#   vaultwarden-backup/host      e.g. ru-1.matswuuu.dev
#   vaultwarden-backup/port      e.g. 22
#   vaultwarden-backup/user      e.g. root
#   vaultwarden-backup/ssh_key   private key (OpenSSH format, trailing newline)
#   vaultwarden-backup/path      remote dir, e.g. /root/backups/vaultwarden/
{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.services.vaultwarden-backup-pull;
  secret = name: config.sops.secrets."vaultwarden-backup/${name}".path;
  stateDir = "${config.xdg.stateHome}/vaultwarden-backup";

  pull = pkgs.writeShellApplication {
    name = "vaultwarden-backup-pull";
    runtimeInputs = with pkgs; [
      openssh
      rsync
      coreutils
      findutils
    ];
    text = ''
      host="$(cat ${secret "host"})"
      port="$(cat ${secret "port"})"
      user="$(cat ${secret "user"})"
      remote_dir="$(cat ${secret "path"})"
      dest=${lib.escapeShellArg cfg.destination}

      mkdir -p "$dest" ${lib.escapeShellArg stateDir}/tmp

      # Dedicated, non-interactive ssh: ignore ~/.ssh/config and the agent,
      # pin the host key on first use in a private known_hosts.
      ssh_cmd="ssh -F /dev/null -p $port -i ${secret "ssh_key"}"
      ssh_cmd+=" -o IdentitiesOnly=yes -o IdentityAgent=none -o BatchMode=yes"
      ssh_cmd+=" -o UserKnownHostsFile=${stateDir}/known_hosts -o StrictHostKeyChecking=accept-new"
      ssh_cmd+=" -o ConnectTimeout=20"

      # Temp files live outside the Syncthing folder so half-downloaded
      # archives are never picked up and synced.
      rsync -a --chmod=F600,D700 --partial \
        --temp-dir=${lib.escapeShellArg stateDir}/tmp \
        --include='vaultwarden_backup_*.tar.gz' --exclude='*' \
        -e "$ssh_cmd" \
        "$user@$host:''${remote_dir%/}/" "$dest/"

      find "$dest" -maxdepth 1 -name 'vaultwarden_backup_*.tar.gz' \
        -mtime +${toString cfg.keepDays} -print -delete

      newest="$(find "$dest" -maxdepth 1 -name 'vaultwarden_backup_*.tar.gz' -mtime -2 | head -1)"
      if [[ -z "$newest" ]]; then
        echo "WARNING: no backup newer than 2 days in $dest -- is the server timer running?" >&2
      fi
    '';
  };
in
{
  options.services.vaultwarden-backup-pull = {
    enable = lib.mkEnableOption "periodic pull of Vaultwarden backups from the infra server";
    destination = lib.mkOption {
      type = lib.types.str;
      default = "${config.home.homeDirectory}/Backups/vaultwarden";
      description = "Local directory (a Syncthing folder) receiving the archives.";
    };
    keepDays = lib.mkOption {
      type = lib.types.ints.positive;
      default = 30;
      description = "Delete local archives older than this many days.";
    };
    onCalendar = lib.mkOption {
      type = lib.types.str;
      # Server backs up daily around 00:00 UTC; poll a few times a day so a
      # PC that was off at that time still catches up the same day.
      default = "*-*-* 00/6:30:00";
      description = "systemd OnCalendar expression for the pull timer.";
    };
  };

  config = lib.mkIf cfg.enable {
    sops.secrets = lib.genAttrs (map (n: "vaultwarden-backup/${n}") [
      "host"
      "port"
      "user"
      "ssh_key"
      "path"
    ]) (_: { });

    home.packages = [ pull ];

    systemd.user.services.vaultwarden-backup-pull = {
      Unit = {
        Description = "Pull Vaultwarden backups into ${cfg.destination}";
        After = [
          "sops-nix.service"
          "network-online.target"
        ];
      };
      Service = {
        Type = "oneshot";
        ExecStart = lib.getExe pull;
      };
    };

    systemd.user.timers.vaultwarden-backup-pull = {
      Unit.Description = "Periodic Vaultwarden backup pull";
      Timer = {
        OnCalendar = cfg.onCalendar;
        Persistent = true;
        RandomizedDelaySec = 300;
      };
      Install.WantedBy = [ "timers.target" ];
    };
  };
}
