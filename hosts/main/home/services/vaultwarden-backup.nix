{ ... }:

{
  # Pulls ~/infra vaultwarden backups into the "vaultwarden-backup" Syncthing
  # folder (~/Backups/vaultwarden). Needs the vaultwarden-backup/* secrets in
  # secrets.yaml (see home/modules/vaultwarden-backup).
  services.vaultwarden-backup-pull.enable = true;
}
