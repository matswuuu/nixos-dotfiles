{ inputs, username, ... }:
{
  sops = {
    defaultSopsFile = "${inputs.self}/secrets.yaml";
    age.keyFile = "/home/${username}/.config/sops/age/keys.txt";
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
