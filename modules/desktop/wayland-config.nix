{ config, ... }:
let
  inherit (config.flake.modules) homeManager;
in
{
  # The Hyprland session's own dotfiles: hypridle, the launcher, waybar, wlogout.
  flake.modules.homeManager.wayland-config =
    { osConfig, pkgs, ... }:
    {
      imports = [
        homeManager.retire-checkout-links
      ];

      xdg.configFile = {
        "hypr/hypridle.conf" = {
          source = ../../config/hypr/hypridle.conf;
          force = true;
        };
        "hypr/hyprlauncher.conf" = {
          source = ../../config/hypr/hyprlauncher.conf;
          force = true;
        };
        "hypr/hyprtoolkit.conf" = {
          source = ../../config/hypr/hyprtoolkit.conf;
          force = true;
        };
        "hypr/scripts" = {
          source = ../../config/hypr/scripts;
          recursive = true;
          force = true;
        };
        "waybar" = {
          source = ../../config/waybar;
          recursive = true;
          force = true;
        };
        "wlogout" = {
          source = ../../config/wlogout;
          recursive = true;
          force = true;
        };
      };
      # Hyprtoolkit/Hyprlauncher only search ~/.local/share/icons and
      # /usr/share/icons, not NixOS' /run/current-system/sw/share/icons.
      # The hicolor fallback theme is the merged tree in the system profile,
      # which carries every app's own icons; the package has only the theme
      # skeleton and would drop them.
      home.file = {
        ".local/share/icons/hicolor" = {
          source = "${osConfig.system.path}/share/icons/hicolor";
          force = true;
        };
        ".local/share/icons/Papirus" = {
          source = "${pkgs.papirus-icon-theme}/share/icons/Papirus";
          force = true;
        };
        ".local/share/icons/breeze" = {
          source = "${pkgs.kdePackages."breeze-icons"}/share/icons/breeze";
          force = true;
        };
      };

    };
}
