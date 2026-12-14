{ config, ... }:
let
  inherit (config.flake.modules) homeManager;
in
{
  flake.modules.homeManager.git = _: {
    xdg.configFile."git/ignore" = {
      source = ../config/git/ignore;
      force = true;
    };
  };

  # Who commits and how GitHub authenticates. Cobb keeps its own git identity,
  # so the portable profile imports only `git`.
  flake.modules.homeManager.git-identity =
    { network, ... }:
    {
      imports = [
        homeManager.git
        homeManager.gh
      ];

      programs.git = {
        enable = true;
        ignores = [ "**/.claude/settings.local.json" ];
        settings = {
          core.hooksPath = "${../config/git/hooks}";
          user = {
            name = network.fullName;
            email = network.workEmail;
          };
          credential = {
            "https://github.com".helper = "!gh auth git-credential";
            "https://gist.github.com".helper = "!gh auth git-credential";
          };
        };
      };
    };
}
