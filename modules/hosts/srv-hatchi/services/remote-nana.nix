{ config, lib, ... }:
let
  wakeNana =
    pkgs: target:
    pkgs.writeShellApplication {
      name = "wake-nana";
      runtimeInputs = [ pkgs.wakeonlan ];
      text = ''
        exec wakeonlan -q -i ${lib.escapeShellArg target.broadcast} ${lib.escapeShellArg target.mac}
      '';
    };
in
{
  # The runner can wake Nana before Hatchi activates this generation.
  perSystem = { pkgs, ... }: { packages.wake-nana = wakeNana pkgs config.private.wakeOnLan.nana; };

  flake.modules.nixos.srv-hatchi =
    {
      config,
      network,
      pkgs,
      ...
    }:
    let
      remote = config.my.hatchi.remoteNana;
      target = network.wakeOnLan.nana;
    in
    {
      environment.systemPackages = [ (wakeNana pkgs target) ];

      services.home-assistant = {
        extraComponents = [ "wake_on_lan" ];
        config.switch = [
          {
            platform = "wake_on_lan";
            name = "Nana";
            inherit (target) mac;
            broadcast_address = target.broadcast;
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
