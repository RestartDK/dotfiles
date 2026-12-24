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
      tree = osConfig.programs.nixarchy.tree;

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
      gtkSync = pkgs.writeShellScriptBin "omarchy-theme-set-gnome" ''
        if ${lib.getExe pkgs.jq} -e '.frameworks.gtk' \
          "''${XDG_STATE_HOME:-$HOME/.local/state}/hyprchroma/settings.json" >/dev/null; then
          exec ${engine.package}/lib/hyprchroma/sync-gtk-theme
        fi
        exec ${tree}/bin/omarchy-theme-set-gnome
      '';

      # Keep the shell's input-transparent fade and failsafe on a separate socket.
      cover = pkgs.runCommand "theme-transition" { } ''
        mkdir "$out"
        ln -s ${tree}/shell/* "$out/"
        substitute ${tree}/shell/restart-cover.qml "$out/theme-cover.qml" \
          --replace-fail restart-cover.sock theme-cover.sock
      '';

      switch = pkgs.writeShellApplication {
        name = "omarchy-switch-mode";
        runtimeInputs = [ pkgs.socat ] ++ lib.optional (engine.enable && engine.targets.gtk) gtkSync;
        runtimeEnv = {
          LIGHT_THEME = omarchy.light.palette;
          DARK_THEME = omarchy.dark.palette;
          THEME_COVER = "${cover}/theme-cover.qml";
        };
        text = builtins.readFile ../../config/omarchy/switch-mode.sh;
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
        xdg.configFile = lib.mkMerge (lib.mapAttrsToList themeFiles omarchy);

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
          # Keep the lock until the fade finishes, without passing it to apps.
          scripts.omarchy = ''
            exec ${lib.getExe' pkgs.util-linux "flock"} --close "$XDG_RUNTIME_DIR/omarchy-switch-mode.lock" \
              ${lib.getExe switch} "$1"
          '';
        };
      };
    };
}
