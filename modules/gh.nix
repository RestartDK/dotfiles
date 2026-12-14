{
  # A plain package: programs.gh would own config.yml, which gh rewrites.
  flake.modules.homeManager.gh =
    { pkgs, ... }:
    {
      home.packages = [ pkgs.gh ];
    };
}
