let
  packages =
    pkgs:
    [
      pkgs.rustc
      pkgs.cargo
      pkgs.rustfmt
      pkgs.clippy
      pkgs.pkg-config
      pkgs.openssl
      pkgs.gnumake
    ]
    ++ pkgs.lib.optional pkgs.stdenv.hostPlatform.isLinux pkgs.gcc;
in
{
  perSystem =
    { pkgs, ... }:
    {
      devPackages = packages pkgs;
    };

  flake.modules.homeManager.rust =
    { pkgs, ... }:
    {
      home.packages = packages pkgs;
    };
}
