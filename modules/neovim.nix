{ config, ... }:
let
  inherit (config.flake.modules) homeManager;
in
{
  # Installed as a plain package: programs.neovim would generate config into
  # the ~/.config/nvim this module links. The rest are the language servers,
  # formatters and linters that config uses, and the tree-sitter CLI.
  flake.modules.homeManager.neovim =
    { pkgs, ... }:
    {
      imports = [
        homeManager.retire-checkout-links
      ];

      home.packages = with pkgs; [
        neovim
        tree-sitter
        nixd
        nixfmt
        rust-analyzer
        stylua
        taplo
        shellcheck
        shfmt
        oxlint
        oxfmt
      ];

      xdg.configFile."nvim" = {
        source = ../config/nvim;
        recursive = true;
        force = true;
      };
    };
}
