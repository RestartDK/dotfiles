{
  flake.modules.homeManager.thefuck = {
    xdg.configFile."thefuck/settings.py" = {
      source = ../config/thefuck/settings.py;
      force = true;
    };
  };
}
