{ config, ... }:
let
  inherit (config.flake.modules) homeManager;
in
{
  flake.modules.homeManager.srv-hatchi =
    { osConfig, ... }:
    {
      imports = [
        homeManager.dev-packages
        homeManager.live-config
        homeManager.ssh
      ];

      home = {
        username = osConfig.my.host.userName;
        homeDirectory = osConfig.my.host.homeDirectory;
        stateVersion = "26.05";
      };

      my.liveConfig = {
        enable = true;
        groups = {
          shell = true;
          git = true;
          editors = true;
          terminalTools = true;
          agents = true;
        };
      };
    };

}
