{ config, inputs, ... }:
let
  inherit (config.flake.modules) nixos;
in
{
  flake.modules.nixos.nixarchy =
    {
      config,
      lib,
      ...
    }:

    let
      user = config.my.host.userName;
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
        displayManagerBackend = "greetd";
        apps._1password.enable = true;
      };

      programs._1password.enable = true;
      programs._1password-gui.polkitPolicyOwners = [ user ];

      home-manager.users.${user} = {
        imports = [ inputs.nixarchy.homeManagerModules.nixarchy ];
        programs.nixarchy = {
          enable = true;
          defaultPlugins.herdr = false;
        };
        my.theme.fromDesktop = true;
        programs.ghostty.settings.config-file = "${inputs.nixarchy.inputs.omarchy}/config/ghostty/config";
        programs.btop.enable = lib.mkForce false;
      };
    };

  flake.modules.nixos.nixarchy-voice = {
    imports = [ nixos.nixarchy ];
    programs.nixarchy.voice.enable = true;
  };
}
