let
  packages = pkgs: [ pkgs.tlaplus ];
in
{
  perSystem =
    { pkgs, ... }:
    {
      devPackages = packages pkgs;
    };

  flake.modules.homeManager.tlaplus =
    { pkgs, ... }:
    {
      home.packages = packages pkgs;
    };
}
