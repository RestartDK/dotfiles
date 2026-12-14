{
  flake.modules.homeManager.gh =
    { pkgs, ... }:
    {
      home.packages = [ pkgs.gh ];
    };
}
