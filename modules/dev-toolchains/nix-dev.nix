let
  packages = pkgs: [
    pkgs.deadnix
    pkgs.statix
    pkgs.actionlint
  ];
in
{
  perSystem =
    { pkgs, ... }:
    {
      devPackages = packages pkgs;
    };

  flake.modules.homeManager.nix-dev =
    { pkgs, ... }:
    {
      home.packages = packages pkgs;
    };
}
