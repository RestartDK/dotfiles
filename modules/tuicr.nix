{
  flake.modules.homeManager.tuicr =
    { config, ... }:
    {
      home.packages = [ config.my.packages.tuicr ];
      xdg.configFile."tuicr/config.toml" = {
        source = ../config/tuicr/config.toml;
        force = true;
      };
    };
}
