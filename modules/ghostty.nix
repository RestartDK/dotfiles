{ config, ... }:
let
  inherit (config.flake.modules) homeManager;
in
{
  flake.modules.homeManager.ghostty =
    { config, pkgs, ... }:
    let
      inherit (config.my.packages) ghostty;
    in
    {
      imports = [
        homeManager.retire-checkout-links
      ];

      programs.ghostty = {
        enable = true;
        # macOS gets Ghostty from the Homebrew cask; pkgs.ghostty is
        # Linux-only and refuses to evaluate on darwin.
        package = if pkgs.stdenv.hostPlatform.isDarwin then null else ghostty;
        settings = {
          shell-integration = "zsh";
          desktop-notifications = true;
          clipboard-read = "allow";
          clipboard-write = "allow";
          cursor-style-blink = false;
          window-padding-x = 8;
          window-padding-y = 6;
          window-padding-balance = true;
          window-save-state = "always";
          keybind = [
            "super+r=reload_config"
            "command+shift+p=toggle_command_palette"
          ];
        };
      };

    };
}
