{ pkgs, ... }:
let
  liquidctl = "${pkgs.liquidctl}/bin/liquidctl";
in
{
  environment.systemPackages = [ pkgs.liquidctl ];
  services.udev.packages = [ pkgs.liquidctl ];

  systemd.services.rgb-off = {
    description = "Turn off RGB lighting";
    wantedBy = [ "multi-user.target" "post-resume.target" ];
    after = [ "post-resume.target" ];
    serviceConfig.Type = "oneshot";
    script = ''
      ${liquidctl} --match "RGB Fusion" initialize
      ${liquidctl} --match "RGB Fusion" set sync color off
    '';
  };
}
