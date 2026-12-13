{
  flake.modules.homeManager.theme-terminal =
    { config, lib, ... }:

    let
      theme = config.my.theme;
    in
    {
      config = lib.mkIf (!theme.stylixDriven && !theme.fromDesktop) {
        programs.btop.settings.color_theme = "TTY";
        programs.ghostty.settings = {
          theme = "dark:TokyoNight,light:TokyoNight Day";
          font-family = "JetBrainsMono Nerd Font Mono";
          font-size = 14;
        };
      };
    };

}
