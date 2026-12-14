{ config, ... }:
let
  inherit (config.flake.modules) homeManager;
in
{
  flake.modules.homeManager.portable =
    { lib, ... }:

    {
      imports = [
        # Consumers set the Pi settings file under its old name.
        (lib.mkRenamedOptionModule [ "my" "liveConfig" "piSettingsFile" ] [ "my" "pi" "settingsFile" ])
        homeManager.shell
        homeManager.git
        homeManager.neovim
        homeManager.terminal-tools
        homeManager.ghostty
        homeManager.pi
        homeManager.claude-skills
        homeManager.theme
        homeManager.cobb-vscode-netns
        homeManager.pi-netns-wrapper
        homeManager.dev-tools
      ];

      # The consumer owns identity, the AI profile, and the host gate. This module
      # contributes the development packages and the dotfiles of the features above.
      # Codex, Claude, opencode and the shared agent trees stay with the consumer.
      # It installs Claude Code but links no skills for it, so the skills come
      # from here.
      my.piNetnsWrapper.enable = true;

      services.lorri.enable = true;
      xdg.enable = true;

      # The consumer installs its own agent CLIs, and there is no dotfiles checkout
      # here for the checkout tools to operate on.
      my.devTools = {
        agents.enable = false;
        checkoutTools.enable = false;
      };

      home.enableNixpkgsReleaseCheck = false;

      # Pi reads its skills from ~/.agents/skills. The consumer owns the skill lock.
      home.file.".agents/skills" = {
        source = ../config/agents/skills;
        recursive = true;
        force = true;
      };

      xdg.configFile."rex/init.lua" = {
        source = ../config/rex/init.lua;
        force = true;
      };

    };

  # What a consumer such as Cobb imports.
  flake.homeManagerModules.default = {
    imports = [
      homeManager.packages
      homeManager.portable
    ];
  };
}
