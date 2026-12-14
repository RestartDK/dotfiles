{
  flake.modules.homeManager.rust =
    { lib, pkgs, ... }:
    {
      home.packages =
        with pkgs;
        [
          rustc
          cargo
          rustfmt
          clippy
          pkg-config
          openssl
          gnumake
        ]
        ++ lib.optionals stdenv.hostPlatform.isLinux [
          gcc
        ];
    };
}
