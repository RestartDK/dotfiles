{ config, ... }:
let
  inherit (config.flake.modules) homeManager;
in
{
  flake.modules.homeManager.wlogout = {
    imports = [ homeManager.retire-checkout-links ];

    xdg.configFile."wlogout" = {
      source = ../../config/wlogout;
      recursive = true;
      force = true;
    };
  };
}
