{ config, lib, ... }:
let
  secret = name: config.sops.secrets.${name}.path;
  settings = lib.recursiveUpdate (builtins.fromJSON (builtins.readFile ./config.json)) {
    bar.light.tapo = {
      email = secret "bar/tapo/email";
      ip = secret "bar/tapo/ip";
      password = secret "bar/tapo/password";
    };
  };
in
{
  programs.mtsw-bar = {
    enable = true;
    inherit settings;
  };
}
