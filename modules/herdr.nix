{
  flake.modules.homeManager.herdr =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    {
      # On macOS the Herdr app brings its own herdr; elsewhere install the CLI.
      home.packages = lib.optional (!pkgs.stdenv.hostPlatform.isDarwin) config.my.packages.herdr;
    };
}
