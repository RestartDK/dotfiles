{ config, ... }:
let
  inherit (config.flake.modules) homeManager;
in
{
  # Config for the Mac-only apps: AeroSpace, SketchyBar, WezTerm, Amp, cmux, Graphite.
  flake.modules.homeManager.macos-apps = _: {
    imports = [
      homeManager.retire-checkout-links
    ];

    xdg.configFile = {
      "aerospace/aerospace.toml" = {
        source = ../config/aerospace/aerospace.toml;
        force = true;
      };
      "graphite/aliases" = {
        source = ../config/graphite/aliases;
        force = true;
      };
      "sketchybar" = {
        source = ../config/sketchybar;
        recursive = true;
        force = true;
      };
      "wezterm/wezterm.lua" = {
        source = ../config/wezterm/wezterm.lua;
        force = true;
      };
      "amp" = {
        source = ../config/amp;
        recursive = true;
        force = true;
      };
      "cmux/cmux.json" = {
        source = ../config/cmux/cmux.json;
        force = true;
      };
    };

  };
}
