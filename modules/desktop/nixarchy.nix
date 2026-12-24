{ config, inputs, ... }:
let
  inherit (config.flake.modules) nixos;
in
{
  flake.modules.nixos.nixarchy =
    {
      config,
      lib,
      pkgs,
      ...
    }:

    let
      user = config.my.host.userName;
      darkman = config.home-manager.users.${user}.services.darkman;
      bindings = pkgs.concatText "hypr-bindings.lua" (
        [
          "${config.programs.nixarchy.tree}/config/hypr/bindings.lua"
          ../../config/hypr/bindings.lua
        ]
        ++ lib.optional darkman.enable (
          pkgs.writeText "theme-toggle.lua" ''
            o.bind("SUPER + ALT + T", "Toggle light and dark mode", "darkman toggle")
          ''
        )
      );
      backgrounds = inputs.omarchy-backgrounds;
      themeDirs = lib.filterAttrs (name: type: type == "directory" && !(lib.hasPrefix "." name)) (
        builtins.readDir backgrounds
      );
    in
    {
      imports = [
        nixos.host-options
        inputs.nixarchy.nixosModules.nixarchy
      ];

      my.desktop = "nixarchy";

      programs.nixarchy = {
        enable = true;
        inherit user;
        displayManagerBackend = "greetd";
        apps._1password.enable = true;
      };

      # Omarchy ships stills separately. Mirror its package layout for omarchy-theme-set.
      environment.sessionVariables.OMARCHY_PACKAGED_THEMES_PATH =
        pkgs.linkFarm "omarchy-packaged-themes"
          (
            lib.mapAttrsToList (theme: _: {
              name = "${theme}/backgrounds";
              path = "${backgrounds}/${theme}";
            }) themeDirs
          );

      programs._1password.enable = true;
      programs._1password-gui.polkitPolicyOwners = [ user ];

      home-manager.users.${user} = {
        imports = [ inputs.nixarchy.homeManagerModules.nixarchy ];
        programs.nixarchy = {
          enable = true;
          defaultPlugins.herdr = false;
          defaultPluginSet.named-workspaces = {
            id = "dkumlin.named-workspaces";
            src = ../../config/omarchy/plugins/named-workspaces;
            placement = "left";
          };
        };
        xdg.configFile."omarchy/hooks/post-boot.d/named-workspaces" = {
          executable = true;
          text = ''
            #!/usr/bin/env bash
            set -euo pipefail
            id=dkumlin.named-workspaces
            state="''${XDG_STATE_HOME:-$HOME/.local/state}/nixarchy"
            marker="$state/named-workspaces-positioned"
            [[ -f "$state/enabled-once/$id" && ! -e "$marker" ]] || exit 0

            move=$(omarchy-shell shell listShellConfig | jq -r --arg id "$id" '
              .bar.layout.left | map(.id) | index(["omarchy.workspaces", $id]) != null
            ')
            if [[ "$move" == true ]]; then
              omarchy bar move "$id" --before omarchy.workspaces
            fi
            touch "$marker"
          '';
        };
        my.theme.fromDesktop = true;
        xdg.configFile."hypr/bindings.lua" = {
          source = bindings;
          force = true;
        };
        programs.ghostty.settings.config-file = "${inputs.nixarchy.inputs.omarchy}/config/ghostty/config";
        programs.btop.enable = lib.mkForce false;
      };
    };

  flake.modules.nixos.nixarchy-voice = {
    imports = [ nixos.nixarchy ];
    programs.nixarchy.voice.enable = true;
  };
}
