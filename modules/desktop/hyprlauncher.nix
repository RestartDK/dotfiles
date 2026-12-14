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
