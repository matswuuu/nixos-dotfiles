{
  nixpkgs,
  home-manager,
  sops-nix,
  catppuccin,
  obsidian-extensions,
  mtsw-bar,
  inputs,
}:

{
  system,
  hostName,
  username,
  nixosModules ? [ ],
  homeModules ? [ ],
}:
{
  nixos = nixpkgs.lib.nixosSystem {
    inherit system;

    specialArgs = {
      inherit
        inputs
        username
        hostName
        ;
    };

    modules = [
      home-manager.nixosModules.home-manager
      sops-nix.nixosModules.sops
      catppuccin.nixosModules.catppuccin

      {
        nixpkgs.overlays = [
          obsidian-extensions.overlays.default

          # nixcord applies its own openasar.patch, which already swaps the
          # OpenH264 path and drops EnableDrDc in src/cmdSwitches.js. nixpkgs'
          # postPatch now does the same with --replace-fail, so it fails after
          # nixcord's patch. Make those substitutions no-ops when already done.
          (final: prev: {
            openasar = prev.openasar.overrideAttrs (old: {
              postPatch =
                builtins.replaceStrings
                  [ "--replace-fail 'libopenh264-" "--replace-fail 'EnableDrDc,'" ]
                  [ "--replace-quiet 'libopenh264-" "--replace-quiet 'EnableDrDc,'" ]
                  (old.postPatch or "");
            });
          })
        ];
      }

      {
        # Silence catppuccin/nix's auto-enroll migration warning for the
        # NixOS module while keeping current behaviour (no ports enrolled).
        catppuccin = {
          enable = true;
          autoEnable = false;
        };
      }

      {
        home-manager = {
          useGlobalPkgs = true;
          useUserPackages = true;
          backupFileExtension = "backup";
          users.${username} = import ../home/default.nix;

          extraSpecialArgs = {
            inherit inputs username;
          };

          sharedModules = [
            sops-nix.homeManagerModules.sops
            catppuccin.homeModules.catppuccin
            mtsw-bar.homeModules.mtsw-bar
            inputs.mtsw-shot.homeModules.mtsw-shot
            inputs.nixcord.homeModules.nixcord
          ]
          ++ homeModules;
        };
      }

      ../nixos/profiles/base.nix
      ../hosts/${hostName}/configuration.nix
    ]
    ++ nixosModules;
  };

  meta = {
    inherit username hostName system;
  };
}
