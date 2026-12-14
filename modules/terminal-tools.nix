{
  flake.modules.homeManager.terminal-tools =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      herdrPackage = config.my.packages.herdr;
      tuicrPackage = config.my.packages.tuicr;
    in
    {
      # On macOS the Herdr app brings its own herdr; elsewhere install the CLI.
      home.packages = [
        tuicrPackage
      ]
      ++ lib.optional (!pkgs.stdenv.hostPlatform.isDarwin) herdrPackage;
      programs.btop = {
        enable = true;
        settings = {
          vim_keys = true;
          proc_sorting = "memory";
        };
      };
      xdg.configFile = {
        "thefuck/settings.py" = {
          source = ../config/thefuck/settings.py;
          force = true;
        };
        "tuicr/config.toml" = {
          source = ../config/tuicr/config.toml;
          force = true;
        };
      };

    };
}
