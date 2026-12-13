{ config, ... }:
let
  inherit (config.flake.modules) generic;
in
{
  flake.modules.nixos.auto-upgrade =
    {
      config,
      lib,
      pkgs,
      ...
    }:

    let
      cfg = config.my.autoUpgrade;
      script = import ./_script.nix {
        inherit cfg pkgs;
        rebuild = lib.getExe config.system.build.nixos-rebuild;
      };
      pad = n: lib.fixedWidthString 2 "0" (toString n);
    in
    {
      imports = [ generic.auto-upgrade-options ];

      config = lib.mkIf cfg.enable {
        my.secrets.keys = lib.mkIf (cfg.accessTokenReference != null) {
          autoUpgradeGithubToken.group = "root";
        };

        systemd.services.auto-upgrade = {
          description = "Rebuild this machine from ${cfg.flake}";
          wants = [ "network-online.target" ];
          after = [
            "network-online.target"
          ]
          ++ lib.optional (cfg.accessTokenReference != null) "opnix-secrets.service";
          restartIfChanged = false;
          unitConfig.X-StopOnRemoval = false;
          path = [
            config.nix.package
            pkgs.git
          ];
          serviceConfig = {
            Type = "oneshot";
            ExecStart = script;
          };
        };

        systemd.timers.auto-upgrade = {
          wantedBy = [ "timers.target" ];
          timerConfig = {
            OnCalendar = "*-*-* ${pad cfg.hour}:${pad cfg.minute}:00";
            # A laptop asleep at that time runs the missed upgrade on wake.
            Persistent = true;
            RandomizedDelaySec = "15min";
          };
        };
      };
    };

}
