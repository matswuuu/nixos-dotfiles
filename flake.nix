{
  description = "My system configuration";

  inputs = {
    nixpkgs = {
      # Pinned: nixpkgs moved pkgs.discord to pkgs/by-name and dropped the
      # `source` argument that nixcord passes via `discord.override`, which
      # breaks evaluation of system.build.toplevel. Unpin once nixcord
      # supports the refactor.
      url = "github:nixos/nixpkgs/nixos-unstable";
    };
    nixpkgs-stable = {
      url = "github:nixos/nixpkgs/nixos-26.05";
    };
    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    sops-nix = {
      url = "github:Mic92/sops-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    catppuccin = {
      url = "github:catppuccin/nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    obsidian-extensions = {
      url = "github:karaolidis/nix-obsidian-extensions";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    nixcord = {
      url = "github:4evy/nixcord";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    mtsw-bar = {
      url = "github:matswuuu/mtsw-bar";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    mtsw-shot = {
      url = "github:matswuuu/mtsw-shot";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    matswuuugram-desktop = {
      url = "git+file:///home/matswuuu/matswuuugram-desktop";
      inputs.nixpkgs.follows = "nixpkgs";
    };
#    matswuuu-vpn = {
#      url = "github:matswuuu/matswuuu-vpn";
#      inputs.nixpkgs.follows = "nixpkgs";
#    };
  };

  outputs =
    {
      nixpkgs,
      home-manager,
      sops-nix,
      catppuccin,
      obsidian-extensions,
      mtsw-bar,
      ...
    }@inputs:
    let
      user = import ./users/matswuuu;
      username = user.username;

      mkHost = import ./lib/mkHost.nix {
        inherit
          nixpkgs
          home-manager
          sops-nix
          catppuccin
          obsidian-extensions
          mtsw-bar
          inputs
          ;
      };

      main = mkHost {
        system = "x86_64-linux";
        hostName = "main";
        inherit username;
        homeModules = [
          ./hosts/main/home/home.nix
        ];
      };
      laptop = mkHost {
        system = "x86_64-linux";
        hostName = "laptop";
        inherit username;
        homeModules = [
          ./hosts/laptop/home/home.nix
        ];
      };
    in
    {
      formatter = {
        main.system = nixpkgs.nixfmt-tree;
        laptop.system = nixpkgs.nixfmt-tree;
      };

      nixosConfigurations = {
        main = main.nixos;
        laptop = laptop.nixos;
      };

      homeConfigurations = {
        "${main.meta.username}@${main.meta.hostName}" = main.home;
        "${laptop.meta.username}@${laptop.meta.hostName}" = laptop.home;
      };

      packages = nixpkgs.lib.genAttrs [ "x86_64-linux" ] (system: {
        openidea = nixpkgs.legacyPackages.${system}.callPackage ./pkgs/openidea { };
        clipman-linux = nixpkgs.legacyPackages.${system}.callPackage ./pkgs/clipman-linux { };
      });
    };
}
