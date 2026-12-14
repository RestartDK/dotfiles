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
        homeManager.shell
        homeManager.git
        homeManager.neovim
        homeManager.tuicr
        homeManager.herdr
        homeManager.btop
        homeManager.thefuck
        homeManager.agents
        homeManager.theme
        homeManager.ssh
      ];

      home = {
        username = osConfig.my.host.userName;
        homeDirectory = osConfig.my.host.homeDirectory;
        stateVersion = "26.05";
      };

    };

}
