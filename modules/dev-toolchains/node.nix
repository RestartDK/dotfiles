let
  packages = pkgs: [
    pkgs.nodejs
    pkgs.pnpm
  ];
in
{
  perSystem =
    { pkgs, ... }:
    {
      devPackages = packages pkgs ++ [ pkgs.bun ];
    };

  flake.modules.homeManager.node =
    { pkgs, ... }:
    {
      programs.bun.enable = true;
      home.packages = packages pkgs;
    };
}
