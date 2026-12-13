{ config, ... }:
let
  inherit (config.flake.modules) homeManager;
in
{
  flake.modules.homeManager.live-config =
    { ... }:

    {
      imports = [
        homeManager.live-config-options
        homeManager.retire-checkout-links
        homeManager.shell
        homeManager.editors
        homeManager.terminal
        homeManager.agents
        homeManager.desktop-config
        homeManager.theme
      ];
    };

}
