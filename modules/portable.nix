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
        homeManager.dev-toolchains
        homeManager.gh
        homeManager.fleet
        homeManager.agent-desktop
      ];

      my.piNetnsWrapper.enable = true;

      services.lorri.enable = true;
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
