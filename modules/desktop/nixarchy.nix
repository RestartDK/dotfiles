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
      backgrounds = pkgs.fetchFromGitHub {
        owner = "omacom";
        repo = "omarchy-themes-backgrounds";
        tag = "v2026.12.01";
        hash = "sha256-L21F5bg6/A1Fjy1yEtdoakQRO3EXQ7zpgr0lPMR8LNg=";
      };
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
        pkgs.runCommandLocal "omarchy-packaged-themes" { }
          ''
            for dir in ${backgrounds}/*/; do
              theme=$(basename "$dir")
              mkdir -p "$out/$theme"
              ln -s "$dir" "$out/$theme/backgrounds"
            done
          '';

      programs._1password.enable = true;
      programs._1password-gui.polkitPolicyOwners = [ user ];

      home-manager.users.${user} = {
        imports = [ inputs.nixarchy.homeManagerModules.nixarchy ];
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
      };
    };

  flake.modules.nixos.nixarchy-voice = {
    imports = [ nixos.nixarchy ];
    programs.nixarchy.voice.enable = true;
  };
}
