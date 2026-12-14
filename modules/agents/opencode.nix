{ config, ... }:
let
  inherit (config.flake.modules) homeManager;
in
{
  flake.modules.homeManager.opencode = _: {
    imports = [
      homeManager.retire-checkout-links
    ];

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
