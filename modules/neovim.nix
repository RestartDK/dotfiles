{ config, ... }:
let
  inherit (config.flake.modules) homeManager;
in
{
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
