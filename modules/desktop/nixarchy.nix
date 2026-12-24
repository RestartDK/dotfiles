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
      bindings = pkgs.concatText "hypr-bindings.lua" [
        "${config.programs.nixarchy.tree}/config/hypr/bindings.lua"
        ../../config/hypr/bindings.lua
      ];
      appSelection = ../../nixarchy-apps.nix;
      backgrounds = inputs.omarchy-backgrounds;
      themeDirs = lib.filterAttrs (name: type: type == "directory" && !(lib.hasPrefix "." name)) (
        builtins.readDir backgrounds
      );
    in
    {
      imports = [
        nixos.host-options
        inputs.nixarchy.nixosModules.nixarchy
      ]
      ++ lib.optional (builtins.pathExists appSelection) appSelection;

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
          # Let Nixarchy enable B E S T once, then respect moves and opt-outs.
          defaultPluginSet.named-workspaces = {
            id = "dkumlin.named-workspaces";
            src = ../../config/omarchy/plugins/named-workspaces;
            placement = "left";
          };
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
