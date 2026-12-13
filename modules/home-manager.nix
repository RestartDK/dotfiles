{ config, inputs, ... }:
let
  inherit (config.flake.modules) homeManager;
  private = config.private;
in
{
  # The Home Manager settings every host shares. The host adds the upstream
  # Home Manager module for its class and its own `home-manager.users` entry.
  flake.modules.generic.home-manager = {
    home-manager = {
      useGlobalPkgs = true;
      useUserPackages = true;
      backupFileExtension = "hm-backup";
      extraSpecialArgs.network = private;
      sharedModules = [
        homeManager.packages
        inputs.rex.homeManagerModules.default
      ];
    };
  };
}
