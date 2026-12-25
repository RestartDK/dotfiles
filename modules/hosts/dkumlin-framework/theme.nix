{ config, ... }:
{
  flake.modules.homeManager.dkumlin-framework =
    { pkgs, ... }:
    {
      imports = [ config.flake.modules.homeManager.theme-omarchy ];

      my.theme.omarchy = {
        dark = {
          palette = "tokyo-dark";
          colors.dark_foreground = "#606994";
          backgrounds = {
            "0-study-night.webp" = ../../theme/backgrounds/study-night.webp;
            "1-rainy-crossing.jpg" = pkgs.fetchurl {
              url = "https://w.wallhaven.cc/full/og/wallhaven-ogw8p7.jpg";
              hash = "sha256-76QG5qe8AiQDqgcqpY2oaZ7UenUPkqRZ02zYZ5MPWnA=";
            };
          };
        };
        light = {
          palette = "tokyo-day";
          colors = {
            foreground = "#233f81";
            bright_foreground = "#233f81";
            selection = "#b0c5f6";
            accent = "#2168c9";
            blue = "#2168c9";
            red = "#cf2359";
          };
          backgrounds = {
            "0-study-day.webp" = ../../theme/backgrounds/study-day.webp;
            "1-morning.jpg" = pkgs.fetchurl {
              url = "https://w.wallhaven.cc/full/o3/wallhaven-o31e5p.jpg";
              hash = "sha256-lghAHIAe+jsi9ixgABiQH81L3mc63sDpxR15gHQcObg=";
            };
            "2-skyline.png" = pkgs.fetchurl {
              url = "https://w.wallhaven.cc/full/e8/wallhaven-e8r7wk.png";
              hash = "sha256-9vem1NZZRPV2spm8yyvQZo39dQIftVKGjwBeRuUqsXQ=";
            };
          };
        };
      };
    };
}
