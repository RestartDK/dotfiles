{ config, ... }:
let
  inherit (config.flake.modules) homeManager;
in
{
  flake.modules.homeManager.agents = {
    imports = [
      homeManager.agent-skills
      homeManager.codex
      homeManager.claude
      homeManager.claude-skills
      homeManager.opencode
      homeManager.pi
    ];
  };
}
