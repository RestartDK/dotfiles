let
  packages = pkgs: [ pkgs.go ];
in
{
  perSystem =
    { pkgs, ... }:
    {
      devPackages = packages pkgs;
    };

  flake.modules.homeManager.go =
    { config, pkgs, ... }:
    let
      goEnv = {
        GOPATH = "${config.xdg.dataHome}/go";
        GOBIN = config.xdg.binHome;
        GOCACHE = "${config.xdg.cacheHome}/go-build";
      };
    in
    {
      home.packages = packages pkgs;
      programs.go = {
        enable = true;
        package = null;
        env = goEnv;
      };
      home.sessionVariables = goEnv;
    };
}
