{ inputs, config, ... }:
let
  signingSecret = name: {
    format = "binary";
    sopsFile = "${inputs.self}/secrets/android/${name}";
    path = "${config.home.homeDirectory}/.android/${name}";
    mode = "0400";
  };
in
{
  sops.secrets = {
    "android/matswuuu-vpn.jks" = signingSecret "matswuuu-vpn.jks";
    "android/matswuuu-vpn.pass" = signingSecret "matswuuu-vpn.pass";
  };
}
