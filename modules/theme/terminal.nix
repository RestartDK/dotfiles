{ config, lib, ... }:

let
  theme = config.my.theme;
in
{
  config = lib.mkIf (!theme.stylixDriven) (
    lib.mkMerge [
      {
        programs.btop.settings.color_theme = "TTY";
        programs.ghostty.settings = {
          font-family = "JetBrainsMono Nerd Font Mono";
          font-size = 14;
        };
      }
      (lib.mkIf (!theme.fromDesktop) {
        programs.ghostty.settings.theme = "dark:TokyoNight,light:TokyoNight Day";
      })
    ]
  );
}
