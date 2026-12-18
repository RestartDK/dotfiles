{ ... }:
{
  flake.modules.nixos.srv-hatchi-runner =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      runnerName = "hatchi-deploy";
      runnerUser = "github-runner";
      runnerDir = "/srv/gh-runner/${runnerName}";
    in
    {
      nix.settings.trusted-users = [
        "root"
        "deploy"
      ];
      # A missing runtime credential must not prevent a recovery rebuild.
      nix.extraOptions = "!include /run/hatchi-credentials/nix.conf";

      users.groups.${runnerUser} = { };
      users.users.${runnerUser} = {
        isSystemUser = true;
        group = runnerUser;
        home = runnerDir;
      };
      systemd.tmpfiles.rules = [ "d ${runnerDir} 0755 ${runnerUser} ${runnerUser} -" ];

      systemd.services."github-runner-${runnerName}" =
        lib.mkIf (config.my.hatchi.infrastructure != null)
          {
            # Never kill a deployment when it switches its own host. The next
            # ephemeral registration picks up the new unit and credentials.
            restartIfChanged = false;
            after = [ "hatchi-credentials.service" ];
            serviceConfig = {
              Restart = lib.mkForce "always";
              RestartSec = "10s";
              RestartSteps = 5;
              RestartMaxDelaySec = "5min";
            };
          };

      services.github-runners.${runnerName} = {
        enable = config.my.hatchi.infrastructure != null;
        name = runnerName;
        url = "https://github.com/RestartDK/dotfiles";
        tokenFile = "/run/hatchi-credentials/registration";
        tokenType = "registration";
        user = runnerUser;
        group = runnerUser;
        extraLabels = [
          "lan-deploy"
          "lan-ci"
        ];
        replace = true;
        ephemeral = true;
        workDir = runnerDir;
        extraPackages = with pkgs; [
          coreutils
          git
          jq
          nix
          openssh
        ];
        serviceOverrides = {
          MemoryMax = "12G";
          CPUQuota = "400%";
        };
      };
    };
}
