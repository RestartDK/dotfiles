{
  flake.modules.homeManager.claude =
    { config, ... }:
    {
      home.packages = [ config.my.packages.claude-code ];

      home.file.".claude/settings.json" = {
        source = ../../config/claude/settings.json;
        force = true;
      };
      home.file.".claude/hooks/usage-statusline.py" = {
        source = ../../config/claude/hooks/usage-statusline.py;
        force = true;
      };

    };
}
