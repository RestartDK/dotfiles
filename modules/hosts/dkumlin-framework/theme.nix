{
  flake.modules.homeManager.dkumlin-framework =
    {
      config,
      lib,
      osConfig,
      pkgs,
      ...
    }:
    let
      engine = osConfig.programs.nixarchyThemeEngine;
      shell = "${osConfig.programs.nixarchy.tree}/shell";

      # Write the GTK palette before announcing the mode. Otherwise Omarchy sets
      # Adwaita first and Hyprchroma flips the mode back and forth to reload CSS.
      gtkSync = pkgs.writeShellScriptBin "omarchy-theme-set-gnome" ''
        if ${lib.getExe pkgs.jq} -e '.frameworks.gtk' \
          "''${XDG_STATE_HOME:-$HOME/.local/state}/hyprchroma/settings.json" >/dev/null; then
          exec ${engine.package}/lib/hyprchroma/sync-gtk-theme
        fi
        exec "$OMARCHY_PATH/bin/omarchy-theme-set-gnome"
      '';

      # Reuse the shell's input-transparent fade and failsafe, but never signal
      # the cover belonging to a shell restart.
      cover = pkgs.runCommand "theme-transition" { } ''
        mkdir "$out"
        ln -s ${shell}/* "$out/"
        substitute ${shell}/restart-cover.qml "$out/theme-cover.qml" \
          --replace-fail restart-cover.sock theme-cover.sock
      '';

      # Use the Mac palettes, with extra contrast for Omarchy's text and selection.
      colors =
        name: overrides:
        (pkgs.formats.toml { }).generate "${name}-colors.toml" (
          lib.removeAttrs config.my.theme.palettes.${name} [
            "family"
            "scheme"
            "wallpaper"
          ]
          // overrides
        );
    in
    {
      xdg.configFile = {
        "omarchy/themes/tokyo-dark/colors.toml".source = colors "tokyo-dark" {
          dark_foreground = "#606994";
        };
        "omarchy/themes/tokyo-dark/backgrounds/1-rainy-crossing.jpg".source = pkgs.fetchurl {
          url = "https://w.wallhaven.cc/full/og/wallhaven-ogw8p7.jpg";
          hash = "sha256-76QG5qe8AiQDqgcqpY2oaZ7UenUPkqRZ02zYZ5MPWnA=";
        };
        "omarchy/themes/tokyo-day/colors.toml".source = colors "tokyo-day" {
          foreground = "#233f81";
          bright_foreground = "#233f81";
          selection = "#b0c5f6";
          accent = "#2168c9";
          blue = "#2168c9";
          red = "#cf2359";
        };
        "omarchy/themes/tokyo-day/backgrounds/1-morning.jpg".source = pkgs.fetchurl {
          url = "https://w.wallhaven.cc/full/o3/wallhaven-o31e5p.jpg";
          hash = "sha256-lghAHIAe+jsi9ixgABiQH81L3mc63sDpxR15gHQcObg=";
        };
        "omarchy/themes/tokyo-day/backgrounds/2-skyline.png".source = pkgs.fetchurl {
          url = "https://w.wallhaven.cc/full/e8/wallhaven-e8r7wk.png";
          hash = "sha256-9vem1NZZRPV2spm8yyvQZo39dQIftVKGjwBeRuUqsXQ=";
        };
      };

      programs.nixarchy.defaultPluginSet.theme-toggle = {
        id = "dkumlin.theme-toggle";
        src = ../../../config/omarchy/plugins/theme-toggle;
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
        scripts.omarchy = ''
          case "$1" in
            light) theme=tokyo-day ;;
            dark) theme=tokyo-dark ;;
            *) exit 1 ;;
          esac
          # Reapplying the same Omarchy theme cycles its wallpaper.
          current="$HOME/.local/state/omarchy/current/theme.name"
          if [[ ! -f $current || $(<"$current") != "$theme" ]]; then
            export OMARCHY_THEME_SYNC_FROM=local OMARCHY_THEME_WAIT=1
            ${lib.optionalString (engine.enable && engine.targets.gtk) ''
              export PATH="${gtkSync}/bin:$PATH"
            ''}

            # The socket appears once every display has its still. Don't let a
            # sleeping display hold up a switch or show a late capture.
            if [[ -n ''${HYPRLAND_INSTANCE_SIGNATURE:-} && $(omarchy-shell lock isLocked) == false ]]; then
              socket="$XDG_RUNTIME_DIR/hypr/$HYPRLAND_INSTANCE_SIGNATURE/theme-cover.sock"
              quickshell -n -p ${cover}/theme-cover.qml </dev/null >/dev/null 2>&1 &
              cover_pid=$!
              for _ in {1..30}; do
                [[ -S $socket ]] && break
                kill -0 "$cover_pid" 2>/dev/null || break
                sleep 0.02
              done
              if [[ -S $socket ]]; then
                reveal() {
                  if kill -0 "$cover_pid" 2>/dev/null && [[ -S $socket ]]; then
                    echo reveal | ${pkgs.socat}/bin/socat - "UNIX-CONNECT:$socket"
                  fi
                }
                trap reveal EXIT
              else
                kill "$cover_pid" 2>/dev/null || true
              fi
            fi
            omarchy theme set "$theme"
          fi
        '';
      };
    };
}
