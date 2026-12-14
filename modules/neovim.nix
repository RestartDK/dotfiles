{ config, ... }:
let
  inherit (config.flake.modules) homeManager;
in
{
  flake.modules.homeManager.neovim = _: {
    imports = [
      homeManager.retire-checkout-links
    ];

    xdg.configFile."nvim" = {
      source = ../config/nvim;
      recursive = true;
      force = true;
    };
  };
}
