{ config, ... }:
let
  inherit (config.flake.modules) homeManager;
in
{
  flake.modules.homeManager.linux-home =
    _:

    {
      imports = [
        homeManager.dev-packages
        homeManager.live-config
        homeManager.ssh
      ];

      my.liveConfig = {
        enable = true;
        groups = {
          shell = true;
          git = true;
          editors = true;
          terminalTools = true;
          ghostty = true;
          agents = true;
        };
      };
    };

}
