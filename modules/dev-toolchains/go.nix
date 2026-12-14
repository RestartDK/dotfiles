{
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
      # programs.go only exports its environment, so go itself is a plain
      # package. The variables also go into the session for non-login shells.
      home.packages = [ pkgs.go ];
      programs.go = {
        enable = true;
        package = null;
        env = goEnv;
      };
      home.sessionVariables = goEnv;
    };
}
