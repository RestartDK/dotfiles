{ config, ... }:
let
  inherit (config.flake.modules) homeManager;
in
{
  flake.modules.homeManager.dev-tools =
    {
      config,
      lib,
      pkgs,
      ...
    }:

    let
      cfg = config.my.devTools;
      flakePkgs = config.my.packages;
    in
    {
      options.my.devTools = {
        agents.enable = lib.mkOption {
          type = lib.types.bool;
          default = true;
          description = "Install the agent CLIs: agent-browser, codex, claude-code, opencode, omp, and pi.";
        };
        checkoutTools.enable = lib.mkOption {
          type = lib.types.bool;
          default = true;
          description = "Install tools that operate on a dotfiles checkout, such as traitor.";
        };
      };

      # Tools with a Home Manager module are enabled through it, so each one is
      # configured where it is installed. The live zshrc initialises fzf, eza and
      # starship itself, so the modules add no shell integration; a consumer can
      # turn it back on. Left as plain packages: go (programs.go only exports its
      # environment), gh (its module would own config.yml, which gh rewrites),
      # neovim (its module generates config into the live-linked ~/.config/nvim)
      # and the agent CLIs (their modules would own the config files
      # the agents module writes).
      config.programs = {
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
        # Installed by programs.direnv, programs.starship and programs.btop in the
        # shell and terminal modules.
      };

      # Host-specific packages go in the host's own `home.packages`, which merges
      # with this list.
      config.home.packages =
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

          neovim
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

          flakePkgs.fleet
          flakePkgs.agent-desktop
        ]
        ++ lib.optionals stdenv.hostPlatform.isLinux [
          gcc
        ]
        ++ lib.optionals cfg.agents.enable [
          flakePkgs.agent-browser
          flakePkgs.codex
          flakePkgs.claude-code
          flakePkgs.opencode
          flakePkgs.omp
          flakePkgs.pi
        ]
        ++ lib.optionals cfg.checkoutTools.enable [
          flakePkgs.traitor
        ];
    };

  flake.modules.homeManager.dev-packages =
    {
      network,
      ...
    }:

    {
      imports = [ homeManager.dev-tools ];

      xdg.enable = true;

      programs.git = {
        enable = true;
        ignores = [ "**/.claude/settings.local.json" ];
        settings = {
          core.hooksPath = "${../config/git/hooks}";
          user = {
            name = network.fullName;
            email = network.workEmail;
          };
          credential = {
            "https://github.com".helper = "!gh auth git-credential";
            "https://gist.github.com".helper = "!gh auth git-credential";
          };
        };
      };
    };

}
