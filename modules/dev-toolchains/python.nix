let
  packages = pkgs: [ pkgs.python3 ];
in
{
  perSystem =
    { pkgs, ... }:
    {
      devPackages = packages pkgs ++ [
        pkgs.uv
        pkgs.poetry
      ];
    };

  flake.modules.homeManager.python =
    { pkgs, ... }:
    {
      programs = {
        uv.enable = true;
        poetry.enable = true;
      };
      home.packages = packages pkgs;
    };
}
