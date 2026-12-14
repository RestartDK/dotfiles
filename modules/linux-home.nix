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
        homeManager.shell
        homeManager.git
        homeManager.neovim
        homeManager.terminal-tools
        homeManager.ghostty
        homeManager.agents
        homeManager.theme
        homeManager.ssh
      ];

    };

}
