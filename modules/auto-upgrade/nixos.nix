{ config, self, ... }:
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
      startUpgrade = "${config.systemd.package}/bin/systemctl --no-block start nixos-upgrade.service";
    in
    {
      imports = [ generic.auto-upgrade-options ];

      config = lib.mkIf cfg.enable {
        my.secrets.keys = lib.mkIf (cfg.accessTokenReference != null) {
          autoUpgradeGithubToken.group = "root";
        };

        system.configurationRevision = self.rev or null;
        system.autoUpgrade = {
          enable = true;
          flake = "${cfg.flake}#${cfg.host}";
          upgrade = false;
          persistent = false;
        };

        systemd.services.nixos-upgrade = {
          startAt = lib.mkForce [ ];
          after = lib.optional (cfg.accessTokenReference != null) "opnix-secrets.service";
          serviceConfig.Nice = 10;
          script = lib.mkMerge [
            (lib.mkBefore ''
              ${import ./_script.nix { inherit cfg pkgs; }}
              previous=$(readlink /run/current-system)
            '')
            (lib.mkAfter ''
              if [[ $(readlink /run/current-system) != "$previous" ]]; then
                systemd-run --user --machine=${config.my.host.userName}@.host --collect \
                  ${pkgs.libnotify}/bin/notify-send "NixOS updated" "Activated the stable desktop configuration" \
                  || echo "Could not notify the desktop" >&2
              fi
            '')
          ];
        };

        systemd.timers.nixos-upgrade = {
          wantedBy = [ "timers.target" ];
          timerConfig = {
            OnBootSec = "1min";
            OnUnitInactiveSec = "2h";
          };
        };

        powerManagement.resumeCommands = startUpgrade;
        networking.networkmanager.dispatcherScripts = [
          {
            source = pkgs.writeShellScript "upgrade-on-reconnect" ''
              if [[ "$2" == up || ( "$2" == connectivity-change && "$CONNECTIVITY_STATE" == FULL ) ]]; then
                ${startUpgrade}
              fi
            '';
          }
        ];
      };
    };

}
