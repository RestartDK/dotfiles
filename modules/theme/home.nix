{ config, ... }:
let
  inherit (config.flake.modules) homeManager generic;
in
{
  flake.modules.homeManager.theme = {
    imports = [
      generic.theme-options
      homeManager.theme-inherit
      homeManager.theme-runtime
      homeManager.theme-terminal
    ];
  };

}
