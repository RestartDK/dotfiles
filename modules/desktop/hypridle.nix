{
  flake.modules.homeManager.hypridle = {
    xdg.configFile."hypr/hypridle.conf" = {
      source = ../../config/hypr/hypridle.conf;
      force = true;
    };
  };
}
