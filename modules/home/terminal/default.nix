{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.my.liveConfig;
  inherit (config.my.packages) ghostty;
  herdrPackage = config.my.packages.herdr;
  tuicrPackage = config.my.packages.tuicr;
in
{
  config = lib.mkIf cfg.enable (
    lib.mkMerge [
      (lib.mkIf cfg.groups.terminalTools {
        # On macOS the Herdr app brings its own herdr; elsewhere install the CLI.
        home.packages = [
          tuicrPackage
        ]
        ++ lib.optional (!pkgs.stdenv.hostPlatform.isDarwin) herdrPackage;
        programs.btop = {
          enable = true;
          # Stylix owns the theme wherever the palette drives the host.
          settings = lib.mkMerge [
            {
              vim_keys = true;
              proc_sorting = "memory";
            }
            (lib.mkIf (!config.my.theme.stylixDriven) { color_theme = "TTY"; })
          ];
        };
        xdg.configFile = {
          "thefuck/settings.py" = {
            source = ../../../config/thefuck/settings.py;
            force = true;
          };
          "tuicr/config.toml" = {
            source = ../../../config/tuicr/config.toml;
            force = true;
          };
        };
      })

      (lib.mkIf cfg.groups.ghostty {
        programs.ghostty = {
          enable = true;
          # macOS gets Ghostty from the Homebrew cask; pkgs.ghostty is
          # Linux-only and refuses to evaluate on darwin.
          package = if pkgs.stdenv.hostPlatform.isDarwin then null else ghostty;
          # Stylix owns the theme, font and size on the Wayland desktop.
          settings = lib.mkMerge [
            {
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
            }
            (lib.mkIf (!config.my.theme.stylixDriven) {
              font-family = "JetBrainsMono Nerd Font Mono";
              font-size = 14;
            })
            (lib.mkIf (!config.my.theme.stylixDriven && !config.my.theme.omarchyDriven) {
              theme = "dark:TokyoNight,light:TokyoNight Day";
            })
            # Omarchy writes the current theme's colours here on every theme
            # switch; the leading ? keeps Ghostty starting before the first one.
            (lib.mkIf config.my.theme.omarchyDriven {
              config-file = "?~/.local/state/omarchy/current/theme/ghostty.conf";
            })
          ];
        };
      })
    ]
  );
}
