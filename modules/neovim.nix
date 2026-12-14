{ config, ... }:
let
  inherit (config.flake.modules) homeManager;
in
{
  # Installed as a plain package: programs.neovim would generate config into
  # the ~/.config/nvim this module links.
  flake.modules.homeManager.neovim =
    { pkgs, ... }:
    {
      imports = [
        homeManager.retire-checkout-links
      ];

      home.packages = [ pkgs.neovim ];

      xdg.configFile."nvim" = {
        source = ../config/nvim;
        recursive = true;
        force = true;
      };
    };
}
