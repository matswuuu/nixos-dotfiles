{ pkgs, lib, ... }:

let
  openidea = pkgs.callPackage ../../../pkgs/openidea { };

  editorMimeTypes = [
    "text/plain"
    "text/x-csrc"
    "text/x-chdr"
    "text/x-c++src"
    "text/x-c++hdr"
    "text/x-java"
    "text/x-python"
    "text/x-script.python"
    "text/x-shellscript"
    "text/x-makefile"
    "text/x-cmake"
    "text/markdown"
    "text/x-markdown"
    "text/css"
    "text/javascript"
    "text/x-typescript"
    "text/x-rust"
    "text/x-go"
    "text/x-kotlin"
    "text/x-nix"
    "text/x-lua"
    "text/x-log"
    "text/csv"
    "text/xml"
    "application/json"
    "application/xml"
    "application/x-yaml"
    "application/toml"
    "application/x-shellscript"
    "application/javascript"
    "application/x-wine-extension-ini"
  ];
in
{
  home.packages = [ openidea ];

  xdg.mimeApps = {
    enable = true;
    defaultApplications = lib.genAttrs editorMimeTypes (_: "openidea.desktop");
  };
}
