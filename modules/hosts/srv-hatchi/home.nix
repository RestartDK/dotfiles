{ config, ... }:
let
  inherit (config.flake.modules) homeManager;
in
{
  flake.modules.homeManager.srv-hatchi =
    { osConfig, ... }:
    {
      imports = [
        homeManager.dev-toolchains
        homeManager.fleet
        homeManager.agent-desktop
        homeManager.traitor
        homeManager.shell
        homeManager.git-identity
        homeManager.neovim
        homeManager.tuicr
        homeManager.herdr
        homeManager.btop
        homeManager.thefuck
        homeManager.agents
        homeManager.theme
        homeManager.ssh
      ];

      programs.rex.config = ../../../config/rex/init.lua;

      home = {
        username = osConfig.my.host.userName;
        homeDirectory = osConfig.my.host.homeDirectory;
        stateVersion = "26.05";
      };

    };

}
