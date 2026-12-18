{ config, lib, ... }:
let
  wakeNana =
    pkgs: inventory:
    pkgs.writeShellApplication {
      name = "wake-nana";
      runtimeInputs = [ pkgs.wakeonlan ];
      text = ''
        exec wakeonlan -q -i ${
          lib.escapeShellArgs [
            inventory.network.broadcast
            inventory.hosts.nana.mac
          ]
        }
      '';
    };
in
{
  # The runner can wake Nana before Hatchi activates this generation.
  perSystem = { pkgs, ... }: { packages.wake-nana = wakeNana pkgs config.private; };

  flake.modules.nixos.srv-hatchi =
    { config, pkgs, ... }:
    let
      remote = config.my.hatchi.remoteNana;
    in
    {
      environment.systemPackages = [ (wakeNana pkgs config.my) ];

      services.home-assistant = {
        extraComponents = [ "wake_on_lan" ];
        config.switch = [
          {
            platform = "wake_on_lan";
            name = "Nana";
            inherit (config.my.hosts.nana) mac;
            broadcast_address = config.my.network.broadcast;
            host = config.my.hosts.nana.lan;
          }
        ];
      };

      services.caddy.virtualHosts = {
        "ollama.${config.my.domain}".extraConfig =
          if remote == null then
            ''respond "Nana endpoint deferred" 503''
          else
            "reverse_proxy ${remote.ollama}";
        "opencode.${config.my.domain}".extraConfig =
          if remote == null then
            ''respond "Nana endpoint deferred" 503''
          else
            "reverse_proxy ${remote.opencode}";
      };
      services.prometheus.scrapeConfigs = lib.optionals (remote != null) [
        {
          job_name = "srv-nana-node";
          static_configs = [ { targets = [ remote.nodeExporter ]; } ];
        }
      ];
    };
}
