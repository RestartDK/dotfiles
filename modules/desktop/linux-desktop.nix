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
        nixos.home-row-mods
        nixos.rex
      ];

      programs.nixarchy.flake = "${config.my.host.homeDirectory}/.config/dotfiles";
      my.helium.enable = true;
      home-manager.users.${config.my.host.userName}.imports = [ homeManager.linux-home ];
    };
}
