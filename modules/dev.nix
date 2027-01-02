{
  config,
  flake-parts-lib,
  inputs,
  lib,
  ...
}:
let
  inherit (config.flake.modules) homeManager;
  shared = [
    homeManager.packages
    homeManager.shell
    homeManager.git
    homeManager.neovim
    homeManager.btop
    homeManager.agent-skills
    homeManager.dev-toolchains
    homeManager.gh
  ];
in
{
  options.perSystem = flake-parts-lib.mkPerSystemOption {
    options.devPackages = lib.mkOption {
      type = lib.types.listOf lib.types.package;
      default = [ ];
      description = "Tools contributed by features to the development shell.";
    };
  };

  config.flake.modules.homeManager.dev-config = {
    imports = shared ++ [
      homeManager.omp
      homeManager.pi
    ];
    disabledModules = [ homeManager.retire-checkout-links ];
    programs.git.enable = true;
  };

  config.flake.modules.homeManager.dev = {
    imports = [
      homeManager.dev-config
      homeManager.omp-cli
      homeManager.pi-cli
    ];
  };

  config.flake.homeManagerModules = {
    inherit (homeManager) dev dev-config;
  };

  config.flake.homeManagerModules.default = {
    imports = shared ++ [
      (lib.mkRenamedOptionModule [ "my" "liveConfig" "piSettingsFile" ] [ "my" "pi" "settingsFile" ])
      homeManager.tuicr
      homeManager.herdr
      homeManager.thefuck
      homeManager.ghostty
      homeManager.omp
      homeManager.pi
      homeManager.theme
      homeManager.cobb-vscode-netns
      homeManager.pi-netns-wrapper
      homeManager.fleet
      homeManager.agent-desktop
    ];

    my.piNetnsWrapper.enable = true;
    services.lorri.enable = true;
    home.enableNixpkgsReleaseCheck = false;

    xdg.configFile."rex/init.lua" = {
      source = ../config/rex/init.lua;
      force = true;
    };
  };

  config.flake.homeConfigurations.dkumlin = inputs.home-manager.lib.homeManagerConfiguration {
    pkgs = inputs.nixpkgs.legacyPackages.x86_64-linux;
    modules = [
      homeManager.dev
      {
        home = {
          username = "dkumlin";
          homeDirectory = "/home/dkumlin";
          stateVersion = "26.11";
        };
        targets.genericLinux.enable = true;
        programs.home-manager.enable = true;
      }
    ];
  };

  config.perSystem =
    { config, pkgs, ... }:
    {
      devShells.dev = pkgs.mkShell {
        packages = config.devPackages ++ [
          pkgs.git
          pkgs.gh
          pkgs.btop
          config.packages.neovim
          config.packages.omp
          config.packages.pi
        ];
        EDITOR = "v";
        VISUAL = "v";
      };
    };
}
