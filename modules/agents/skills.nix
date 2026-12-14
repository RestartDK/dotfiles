{ config, ... }:
let
  inherit (config.flake.modules) homeManager;
in
{
  flake.modules.homeManager.agent-skills = {
    imports = [ homeManager.retire-checkout-links ];

    home.file.".agents/skills" = {
      source = ../../config/agents/skills;
      recursive = true;
      force = true;
    };

    home.file.".claude/skills" = {
      source = builtins.path {
        name = "claude-skills";
        path = ../../config/agents/skills;
        filter = path: _: baseNameOf path != ".system";
      };
      recursive = true;
      force = true;
    };
  };

  flake.modules.homeManager.agent-skill-lock = {
    home.file.".agents/.skill-lock.json" = {
      source = ../../config/agents/.skill-lock.json;
      force = true;
    };
  };
}
