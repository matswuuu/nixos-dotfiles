{
  config,
  inputs,
  username,
  ...
}:

{
  sops = {
    defaultSopsFile = "${inputs.self}/secrets.yaml";
    # Not under /home: activation (setupSecrets) runs in the initrd, before
    # the @home subvolume is mounted. Shared with Home Manager's sops
    # (home/modules/sops), so it's owned by the user, mode 0400.
    age.keyFile = "/var/lib/sops-nix/key.txt";
    secrets."syncthing/gui_password" = {
      owner = username;
    };
  };

  # Syncthing only creates the .stfolder marker for directories it creates
  # itself; .stignore from ignorePatterns can create the dir first.
  systemd.tmpfiles.rules = [
    "d /home/${username}/Documents/phone-photos 0755 ${username} users -"
    "d /home/${username}/Documents/phone-photos/.stfolder 0755 ${username} users -"
  ];

  services.syncthing = {
    enable = true;
    user = username;
    dataDir = "/home/${username}/Sync";
    configDir = "/home/${username}/.config/syncthing";
    openDefaultPorts = true;
    guiPasswordFile = config.sops.secrets."syncthing/gui_password".path;

    overrideDevices = true;
    overrideFolders = true;

    settings = {
      gui.user = username;

      devices = {
        s24fe-phone = {
          id = "D3VZM5S-4BM33TO-AA7VK6A-QRLGC67-RT2QRIF-CA4ULRP-ZDN6ZZG-VKIAFQG";
        };
      };

      folders = {
        "identity" = {
          path = "/home/${username}/Documents/identity";
          devices = [ "s24fe-phone" ];
        };
        "obsidian-work" = {
          path = "/home/${username}/Documents/Obsidian/Work";
          devices = [ "s24fe-phone" ];
        };
        "obsidian-personal" = {
          path = "/home/${username}/Documents/Obsidian/Personal";
          devices = [ "s24fe-phone" ];
        };
        "school" = {
          path = "/home/${username}/Documents/school";
          devices = [ "s24fe-phone" ];
        };
        "vaultwarden-backup" = {
          path = "/home/${username}/Backups/vaultwarden";
          devices = [ "s24fe-phone" ];
        };
        "phone-photos" = {
          path = "/home/${username}/Documents/phone-photos";
          devices = [ "s24fe-phone" ];
          type = "receiveonly";
          ignoreDelete = true;
          versioning = {
            type = "trashcan";
            params.cleanoutDays = "0";
          };
          ignorePatterns = [
            "(?i).trashed-*"
            "(?i).pending-*"
          ]
          ++ map (ext: "(?i)!*.${ext}") [
            "jpg"
            "jpeg"
            "png"
            "gif"
            "webp"
            "heic"
            "heif"
            "avif"
            "bmp"
            "tif"
            "tiff"
            "dng"
          ]
          ++ [ "*" ];
        };
      };
    };
  };
}
