{ config, ... }:
let
  inherit (config.flake.modules) homeManager;
in
{
  # Every agent this repository configures, with the shared skills. A consumer
  # that owns some of them imports the single modules instead.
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
