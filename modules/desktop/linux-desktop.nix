{ config, ... }:
let
  inherit (config.flake.modules) nixos homeManager;
in
{
  flake.modules.nixos.linux-desktop =
    { config, ... }:
    {
      imports = [
        nixos.nixarchy-voice
        nixos.apps
        nixos.steam
        nixos.helium
        nixos.ollama
        nixos.rex
      ];

      programs.nixarchy.flake = "${
        config.home-manager.users.${config.my.host.userName}.xdg.configHome
      }/dotfiles";
      my.helium.enable = true;
      home-manager.users.${config.my.host.userName} = {
        imports = [
          homeManager.linux-home
          homeManager.desktop-shortcuts
        ];
      };
    };

  flake.modules.homeManager.desktop-shortcuts =
    {
      config,
      lib,
      osConfig,
      pkgs,
      ...
    }:
    {
      # Install in the profile so a customized local entry still takes precedence.
      home.packages = [
        (pkgs.makeDesktopItem {
          name = "settings-nixos-config";
          desktopName = "NixOS Config";
          genericName = "NixOS Configuration";
          comment = "Open the NixOS configuration repository";
          exec = ''xdg-open "${osConfig.programs.nixarchy.flake}"'';
          icon = "folder";
          categories = [
            "Settings"
            "System"
          ];
          keywords = [
            "settings"
            "nixos"
            "nix"
            "config"
          ];
        })
      ];

      home.activation.retireDesktopShortcuts = lib.hm.dag.entryAfter [ "linkGeneration" ] ''
        run ${pkgs.bash}/bin/bash ${./retire-desktop-shortcuts.sh} \
          ${lib.escapeShellArg config.xdg.dataHome} ${lib.escapeShellArg config.xdg.stateHome}
      '';
    };
}
