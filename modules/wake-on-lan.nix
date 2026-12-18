{ config, lib, ... }:
let
  wakeOnLan =
    {
      pkgs,
      mac,
      broadcast,
    }:
    pkgs.writeShellApplication {
      name = "wake-nana";
      runtimeInputs = [ pkgs.wakeonlan ];
      text = ''
        exec wakeonlan -q -i ${lib.escapeShellArg broadcast} ${lib.escapeShellArg mac}
      '';
    };
in
{
  # The runner can wake Nana before Hatchi activates this generation.
  perSystem =
    { pkgs, ... }:
    {
      packages.wake-nana = wakeOnLan {
        inherit pkgs;
        inherit (config.private.hosts.nana) mac;
        inherit (config.private.network) broadcast;
      };
    };

  flake.modules.nixos.srv-nana = {
    networking.interfaces.enp6s0.wakeOnLan = {
      enable = true;
      policy = [ "magic" ];
    };
    # Reapply magic-packet wake when NetworkManager activates the wired profile.
    networking.networkmanager.settings.connection-nana = {
      match-device = "interface-name:enp6s0";
      "ethernet.wake-on-lan" = 64;
    };
  };

  flake.modules.nixos.srv-hatchi =
    { config, pkgs, ... }:
    let
      inherit (config.my.hosts.nana) mac lan;
      inherit (config.my.network) broadcast;
    in
    {
      environment.systemPackages = [ (wakeOnLan { inherit pkgs mac broadcast; }) ];

      services.home-assistant = {
        extraComponents = [ "wake_on_lan" ];
        config.switch = [
          {
            platform = "wake_on_lan";
            name = "Nana";
            inherit mac;
            broadcast_address = broadcast;
            host = lan;
          }
        ];
      };
    };
}
