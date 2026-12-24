{ config, ... }:
let
  inherit (config.flake.modules) generic;
in
{
  flake.modules.darwin.auto-upgrade =
    {
      config,
      lib,
      pkgs,
      ...
    }:

    let
      cfg = config.my.autoUpgrade;
      script = pkgs.writeShellScript "auto-upgrade" ''
        set -euo pipefail
        ${import ./_script.nix { inherit cfg pkgs; }}
        exec /run/current-system/sw/bin/darwin-rebuild switch \
          --flake ${lib.escapeShellArg "${cfg.flake}#${cfg.host}"} --refresh
      '';
      logFile = "/var/log/auto-upgrade.log";
    in
    {
      imports = [ generic.auto-upgrade-options ];

      config = lib.mkIf cfg.enable {
        my.secrets.keys = lib.mkIf (cfg.accessTokenReference != null) {
          autoUpgradeGithubToken.group = "wheel";
        };

        launchd.daemons.auto-upgrade.serviceConfig = {
          ProgramArguments = [ "${script}" ];
          StartCalendarInterval = [
            {
              Hour = cfg.hour;
              Minute = cfg.minute;
            }
          ];
          EnvironmentVariables.PATH = lib.concatStringsSep ":" [
            "/run/current-system/sw/bin"
            "/nix/var/nix/profiles/default/bin"
            "${pkgs.git}/bin"
            "/usr/bin"
            "/bin"
            "/usr/sbin"
            "/sbin"
          ];
          StandardOutPath = logFile;
          StandardErrorPath = logFile;
        };
      };
    };

}
