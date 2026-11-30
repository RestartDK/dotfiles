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
      description = "Install the agent CLIs: agent-browser, codex, claude-code, opencode, and pi.";
    };
    checkoutTools.enable = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Install tools that operate on a dotfiles checkout, such as traitor.";
    };
  };

  # Host-specific packages go in the host's own `home.packages`, which merges
  # with this list.
  config.home.packages =
    with pkgs;
    [
      eza
      fd
      ripgrep
      fzf
      direnv
      bat
      jq
      yq
      btop
      starship
      bun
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
      uv
      poetry
      lazygit
      gh
      (yazi.override {
        _7zz = _7zz-rar;
      })
      file
      ffmpeg
      _7zz-rar
      poppler-utils
      zoxide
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
      flakePkgs.pi
    ]
    ++ lib.optionals cfg.checkoutTools.enable [
      flakePkgs.traitor
    ];
}
