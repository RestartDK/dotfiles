{
  config,
  flake-parts-lib,
  inputs,
  lib,
  ...
}:
let
  inherit (config.flake.modules) homeManager;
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
    imports = [
      homeManager.packages
      homeManager.shell
      homeManager.git
      homeManager.neovim
      homeManager.btop
      homeManager.agent-skills
      homeManager.dev-toolchains
      homeManager.gh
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
