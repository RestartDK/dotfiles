{ config, ... }:
let
  inherit (config.flake.modules) homeManager;
in
{
  flake.modules.homeManager.portable =
    { lib, ... }:

    {
      imports = [
        (lib.mkRenamedOptionModule [ "my" "liveConfig" "piSettingsFile" ] [ "my" "pi" "settingsFile" ])
        homeManager.shell
        homeManager.git
        homeManager.neovim
        homeManager.tuicr
        homeManager.herdr
        homeManager.btop
        homeManager.thefuck
        homeManager.ghostty
        homeManager.omp
        homeManager.pi
        homeManager.agent-skills
        homeManager.theme
        homeManager.cobb-vscode-netns
        homeManager.pi-netns-wrapper
        homeManager.dev-tools
      ];

      my.piNetnsWrapper.enable = true;

      services.lorri.enable = true;
      xdg.enable = true;

      my.devTools = {
        agents.enable = false;
        checkoutTools.enable = false;
      };

      home.enableNixpkgsReleaseCheck = false;

      xdg.configFile."rex/init.lua" = {
        source = ../config/rex/init.lua;
        force = true;
      };

    };

  flake.homeManagerModules.default = {
    imports = [
      homeManager.packages
      homeManager.portable
    ];
  };
}
