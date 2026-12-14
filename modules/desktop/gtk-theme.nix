{
  flake.modules.homeManager.gtk-theme =
    { pkgs, ... }:
    {
      gtk = {
        enable = true;
        iconTheme = {
          package = pkgs.papirus-icon-theme;
          name = "Papirus";
        };
        colorScheme = "dark";
      };

      home.pointerCursor = {
        enable = true;
        package = pkgs.adwaita-icon-theme;
        name = "Adwaita";
        size = 24;
        gtk.enable = true;
        x11.enable = true;
        dotIcons.enable = true;
      };
    };
}
