{
  flake.modules.homeManager.theme-omarchy =
    {
      config,
      lib,
      osConfig,
      pkgs,
      ...
    }:
    let
      inherit (config.my.theme) omarchy palettes;
      engine = osConfig.programs.nixarchyThemeEngine;

      themeFiles =
        _: style:
        let
          dir = "omarchy/themes/${style.palette}";
          colors = lib.removeAttrs palettes.${style.palette} [
            "family"
            "scheme"
            "wallpaper"
          ];
        in
        {
          "${dir}/colors.toml".source = (pkgs.formats.toml { }).generate "${style.palette}-colors.toml" (
            colors // style.colors
          );
        }
        // lib.mapAttrs' (
          name: source: lib.nameValuePair "${dir}/backgrounds/${name}" { inherit source; }
        ) style.backgrounds;

      # Prepare GTK colors before publishing the mode so Hyprchroma doesn't
      # flip through the opposite mode to force apps to reload their CSS.
      gtkSync = pkgs.linkFarm "omarchy-gtk-sync" {
        omarchy-theme-set-gnome = "${engine.package}/lib/hyprchroma/sync-gtk-theme";
      };
    in
    {
      options.my.theme.omarchy = lib.genAttrs [ "light" "dark" ] (mode: {
        palette = lib.mkOption {
          type = lib.types.enum (lib.attrNames (lib.filterAttrs (_: p: p.mode == mode) palettes));
          description = "Omarchy palette for ${mode} mode.";
        };
        colors = lib.mkOption {
          type = lib.types.attrsOf (lib.types.strMatching "#[0-9a-fA-F]{6}");
          default = { };
          description = "Host-specific overrides for the palette colors.";
        };
        backgrounds = lib.mkOption {
          type = lib.types.attrsOf lib.types.path;
          description = "Wallpaper files by name for ${mode} mode.";
        };
      });

      config = {
        my.theme.runtime = lib.mapAttrs (_: style: style.palette) omarchy;
        xdg.configFile = lib.mkMerge (
          lib.mapAttrsToList themeFiles omarchy
          ++ [
            {
              # Stylus imports a copy into each Helium profile.
              "stylus/spotify.user.css".source = ../../config/theme/spotify.user.css;
              "omarchy/theme-toggle.json".text = builtins.toJSON {
                inherit (config.my.theme.runtime) dark light;
                darkman = lib.getExe config.services.darkman.package;
                gtkPath = lib.optionalString (engine.enable && engine.targets.gtk) "${gtkSync}";
              };
            }
          ]
        );

        programs.nixarchy.defaultPluginSet.theme-toggle = {
          id = "dkumlin.theme-toggle";
          src = ../../config/omarchy/plugins/theme-toggle;
          placement = "centerBegin";
        };

        services.darkman = {
          enable = true;
          settings = {
            # Paris sunrise/sunset, without a location service.
            lat = 48.86;
            lng = 2.35;
            usegeoclue = false;
          };
          scripts.omarchy = ''exec omarchy-shell dkumlin.theme-toggle apply "$1"'';
        };
      };
    };
}
