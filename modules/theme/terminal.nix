{ config, lib, ... }:

# Terminal colours and fonts. modules/home/terminal only sets how the tools
# behave; the theme layer decides how they look. Stylix styles both itself where
# it drives the host. Elsewhere this sets the static fallback, unless the
# desktop themes them at runtime, as nixarchy does.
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
