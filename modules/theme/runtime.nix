{
  flake.modules.homeManager.theme-runtime =
    {
      config,
      lib,
      pkgs,
      ...
    }:

    let
      theme = config.my.theme;

      paletteFile =
        palette:
        lib.concatLines (
          [
            "mode=${palette.mode}"
            "family=${palette.family}"
            "scheme=${palette.scheme}"
          ]
          ++ lib.optional (palette.wallpaper != null) "background_image=${palette.wallpaper}"
          ++ lib.mapAttrsToList (role: value: "${role}=${value}") (
            lib.removeAttrs palette [
              "mode"
              "family"
              "scheme"
              "wallpaper"
            ]
          )
        );
      ghosttyTheme =
        name: palette:
        pkgs.runCommand "ghostty-theme-${name}" { nativeBuildInputs = [ pkgs.gawk ]; } ''
          awk -v palette=${pkgs.writeText "palette-${name}" (paletteFile palette)} \
            -f ${../../config/theme/subst.awk} \
            ${../../config/theme/templates/ghostty.conf.tpl} > $out
        '';
    in
    {
      options.my.theme.runtime = {
        light = lib.mkOption {
          type = lib.types.str;
          default = "tokyo-day";
          description = "Palette rendered while the runtime mode is light.";
        };

        dark = lib.mkOption {
          type = lib.types.str;
          default = "tokyo-dark";
          description = "Palette rendered while the runtime mode is dark.";
        };
      };

      config = lib.mkIf theme.stylixDriven {
        assertions = [
          {
            assertion =
              builtins.hasAttr theme.runtime.light theme.palettes
              && builtins.hasAttr theme.runtime.dark theme.palettes;
            message = "my.theme.runtime must name entries of my.theme.palettes";
          }
        ];

        xdg.configFile = {
          "theme" = {
            source = ../../config/theme;
            recursive = true;
            force = true;
          };

          "ghostty/themes/live-dark".source = ghosttyTheme "dark" theme.palettes.${theme.runtime.dark};
          "ghostty/themes/live-light".source = ghosttyTheme "light" theme.palettes.${theme.runtime.light};
        };

        xdg.dataFile = lib.mkMerge [
          {
            "theme/modes".text = ''
              dark ${theme.runtime.dark}
              light ${theme.runtime.light}
            '';

            "theme/starship-base.toml".source = (pkgs.formats.toml { }).generate "starship-base" (
              config.programs.starship.settings // { palette = "base16"; }
            );
          }
          (lib.mapAttrs' (
            name: palette: lib.nameValuePair "theme/palettes/${name}" { text = paletteFile palette; }
          ) theme.palettes)
        ];

        home.file."${config.programs.starship.configPath}".enable = lib.mkForce false;

        home.packages = [
          (pkgs.writeShellScriptBin "theme" ''
            exec "''${XDG_CONFIG_HOME:-$HOME/.config}/theme/render" "$@"
          '')
        ]
        ++ lib.optionals pkgs.stdenv.hostPlatform.isDarwin [ pkgs.desktoppr ];
      };
    };

}
