{
  flake.modules.homeManager.cli-tools =
    {
      lib,
      pkgs,
      ...
    }:

    {
      xdg.enable = true;

      # Tools with a Home Manager module are enabled through it, so each one is
      # configured where it is installed. The live zshrc initialises fzf, eza and
      # starship itself, so the modules add no shell integration; a consumer can
      # turn it back on. Left as plain packages: go (programs.go only exports its
      # environment) and gh (its module would own config.yml, which gh rewrites).
      # Installed elsewhere: direnv, starship and btop by the shell and terminal
      # modules, neovim by the neovim module, the agent CLIs by their own modules.
      programs = {
        eza = {
          enable = true;
          enableZshIntegration = lib.mkDefault false;
        };
        fd.enable = true;
        ripgrep.enable = true;
        fzf = {
          enable = true;
          enableZshIntegration = lib.mkDefault false;
        };
        bat.enable = true;
        jq.enable = true;
        bun.enable = true;
        uv.enable = true;
        poetry.enable = true;
        lazygit = {
          enable = true;
          enableZshIntegration = lib.mkDefault false;
        };
        yazi = {
          enable = true;
          enableZshIntegration = lib.mkDefault false;
          package = lib.mkDefault (pkgs.yazi.override { _7zz = pkgs._7zz-rar; });
        };
        zoxide = {
          enable = true;
          enableZshIntegration = lib.mkDefault false;
        };
      };

      # Host-specific packages go in the host's own `home.packages`, which merges
      # with this list.
      home.packages =
        with pkgs;
        [
          yq
          go
          rustc
          cargo
          rust-analyzer
          rustfmt
          clippy
          tlaplus
          pkg-config
          openssl
          python3
          gh
          file
          ffmpeg
          _7zz-rar
          poppler-utils
          resvg
          imagemagick

          nixd
          nixfmt
          deadnix
          statix
          actionlint
          shellcheck
          shfmt
          oxlint
          oxfmt
          taplo
          gnumake
          nodejs
          pnpm
          tree-sitter
          unzip
          stylua
        ]
        ++ lib.optionals stdenv.hostPlatform.isLinux [
          gcc
        ];
    };
}
