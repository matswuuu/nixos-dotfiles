{ inputs, ... }:
let
  # Shared with the NixOS sops module (nixos/services/syncthing.nix), which
  # can't read it from /home: activation runs in the initrd before /home is
  # mounted. Owned by the user (0400) so this Home Manager module can read it.
  keyFile = "/var/lib/sops-nix/key.txt";
in
{
  # For the sops CLI (sops edit/decrypt secrets.yaml).
  home.sessionVariables.SOPS_AGE_KEY_FILE = keyFile;

  sops = {
    defaultSopsFile = "${inputs.self}/secrets.yaml";
    age.keyFile = keyFile;
    secrets = {
      "bar/tapo/ip" = { };
      "bar/tapo/email" = { };
      "bar/tapo/password" = { };
      "vds/host" = { };
      "ssh/hosts/ru-1" = { };
      "ssh/hosts/nl-1" = { };
      "opencode/domain" = { };
      "firefox/sync_domain" = { };
      "clipman/domain" = { };
    };
  };
}
