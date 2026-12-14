{
  flake.modules.homeManager.herdr =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    {
      home.packages = lib.optional (!pkgs.stdenv.hostPlatform.isDarwin) config.my.packages.herdr;
    };
}
