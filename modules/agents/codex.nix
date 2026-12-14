{
  flake.modules.homeManager.codex =
    { config, ... }:
    {
      home.packages = [ config.my.packages.codex ];

      home.file.".codex/AGENTS.md" = {
        source = ../../config/codex/AGENTS.md;
        force = true;
      };
      home.file.".codex/hooks.json" = {
        source = ../../config/codex/hooks.json;
        force = true;
      };
      home.file.".codex/rules/default.rules" = {
        source = ../../config/codex/rules/default.rules;
        force = true;
      };

    };
}
