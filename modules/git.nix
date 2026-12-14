{
  flake.modules.homeManager.git = _: {
    xdg.configFile."git/ignore" = {
      source = ../config/git/ignore;
      force = true;
    };
  };
}
