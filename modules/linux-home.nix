{ config, ... }:
let
  inherit (config.flake.modules) homeManager;
in
{
  flake.modules.homeManager.linux-home =
    _:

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
        homeManager.ghostty
        homeManager.hex
        homeManager.rex
        homeManager.agents
        homeManager.theme
        homeManager.ssh
      ];

    };

}
