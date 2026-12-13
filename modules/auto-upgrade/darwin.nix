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
      script = import ./_script.nix {
        inherit cfg pkgs;
        rebuild = "/run/current-system/sw/bin/darwin-rebuild";
      };
      logFile = "/var/log/auto-upgrade.log";
    in
    {
      imports = [ generic.auto-upgrade-options ];

      config = lib.mkIf cfg.enable {
        my.secrets.keys = lib.mkIf (cfg.accessTokenReference != null) {
          autoUpgradeGithubToken.group = "wheel";
        };

        # nix-darwin has no system.autoUpgrade, so this is the same run as a root
        # launchd daemon. launchd runs a calendar job missed during sleep on wake.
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
            # git+https inputs, such as mangy, need git.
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
