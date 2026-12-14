{ config, ... }:
let
  inherit (config.flake.modules) homeManager;
in
{
  flake.modules.homeManager.waybar = {
    imports = [ homeManager.retire-checkout-links ];

    xdg.configFile."waybar" = {
      source = ../../config/waybar;
      recursive = true;
      force = true;
    };
  };
}
