{
  flake.modules.homeManager.hyprlauncher =
    { osConfig, pkgs, ... }:
    {
      xdg.configFile."hypr/hyprlauncher.conf" = {
        source = ../../config/hypr/hyprlauncher.conf;
        force = true;
      };
      xdg.configFile."hypr/hyprtoolkit.conf" = {
        source = ../../config/hypr/hyprtoolkit.conf;
        force = true;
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
