{
  flake.modules.homeManager.tlaplus =
    { pkgs, ... }:
    {
      home.packages = [ pkgs.tlaplus ];
    };
}
