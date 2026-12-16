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

        apps = {
          _1password.enable = true;
          steam.enable = true;
        };

        voice.enable = true;
      };

      programs._1password.enable = true;
      programs._1password-gui.polkitPolicyOwners = [ user ];

      home-manager.users.${user} = {
        imports = [
          inputs.nixarchy.homeManagerModules.nixarchy
          inputs.hex.homeManagerModules.hex
        ];
        programs.nixarchy = {
          enable = true;
          defaultPlugins.herdr = false;
          plugins."dkumlin.named-workspaces".src = ../../config/omarchy/plugins/named-workspaces;
        };
        my.theme.fromDesktop = true;
        xdg.configFile."hypr/bindings.lua" = {
          source = bindings;
          force = true;
        };
        programs.ghostty.settings.config-file = "${inputs.nixarchy.inputs.omarchy}/config/ghostty/config";
        programs.btop.enable = lib.mkForce false;
        programs.hex = {
          enable = true;
          autostart = true;
          installModel = true;
        };
      };
    };

}
