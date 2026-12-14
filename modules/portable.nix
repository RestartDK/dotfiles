{ config, ... }:
let
  inherit (config.flake.modules) homeManager;
in
{
  flake.modules.homeManager.portable =
    {
      ...
    }:

    {
      imports = [
        homeManager.live-config
        homeManager.cobb-vscode-netns
        homeManager.pi-netns-wrapper
        homeManager.dev-tools
      ];

      # The consumer owns identity, the AI profile, and the host gate. This module
      # contributes the development packages and the live-config groups only.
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

      xdg.configFile."rex/init.lua" = {
        source = ../config/rex/init.lua;
        force = true;
      };

      my.liveConfig = {
        enable = true;
        piSkillsPath = "config/agents/skills";
        groups = {
          shell = true;
          git = true;
          editors = true;
          terminalTools = true;
          ghostty = true;
          pi = true;
          # The consumer installs Claude Code but links no skills for it.
          claudeSkills = true;

          # The consumer owns Codex, Claude, opencode, and the shared agent trees.
          agents = false;
          agentSkills = false;
          codex = false;
          claude = false;
          opencode = false;
        };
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
