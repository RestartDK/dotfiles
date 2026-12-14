{ config, ... }:
let
  inherit (config.flake.modules) homeManager;
in
{
  flake.modules.homeManager.agents = {
    imports = [
      homeManager.agent-skills
      homeManager.agent-skill-lock
      homeManager.codex
      homeManager.claude
      homeManager.opencode
      homeManager.omp
      homeManager.pi
    ];
  };
}
