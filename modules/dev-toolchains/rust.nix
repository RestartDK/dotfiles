{
  # rust-analyzer is installed by the neovim module, which uses it.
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
          # Native build inputs for crates that link C libraries.
          pkg-config
          openssl
          gnumake
        ]
        ++ lib.optionals stdenv.hostPlatform.isLinux [
          gcc
        ];
    };
}
