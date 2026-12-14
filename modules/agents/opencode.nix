{ config, ... }:
let
  inherit (config.flake.modules) homeManager;
in
{
  flake.modules.homeManager.opencode =
    { config, ... }:
    {
      imports = [
        homeManager.retire-checkout-links
      ];

      home.packages = [ config.my.packages.opencode ];

      xdg.configFile."opencode/opencode.json" = {
        source = ../../config/opencode/opencode.json;
        force = true;
      };
      xdg.configFile."opencode/package.json" = {
        source = ../../config/opencode/package.json;
        force = true;
      };
      xdg.configFile."opencode/plugins" = {
        source = ../../config/opencode/plugins;
        recursive = true;
        force = true;
      };

    };
}
