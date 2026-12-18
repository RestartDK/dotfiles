_: {
  hatchi.credentialNames = [
    "runnerAccessToken"
    "runnerRegistrationToken"
  ];

  flake.modules.nixos.srv-hatchi =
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
      enabled = config.my.hatchi.onepassword.references.runnerRegistrationToken != null;
      secrets = config.my.hatchi.secretFiles;
      accessTokensFile = "/run/hatchi-onepassword/runner-nix.conf";
      template = pkgs.writeText "runner-nix.conf" ''
        access-tokens = github.com=@runner-access-token@
      '';
      renderAccessToken = lib.mkAfter ''
        [[ $(<${secrets.runnerAccessToken}) =~ ^[a-zA-Z0-9_]+$ ]]
        ${pkgs.coreutils}/bin/install -m600 ${template} ${accessTokensFile}.new
        ${pkgs.replace-secret}/bin/replace-secret '@runner-access-token@' ${secrets.runnerAccessToken} ${accessTokensFile}.new
        ${pkgs.coreutils}/bin/chgrp ${runnerUser} ${accessTokensFile}.new
        ${pkgs.coreutils}/bin/chmod 640 ${accessTokensFile}.new
        ${pkgs.coreutils}/bin/mv -fT ${accessTokensFile}.new ${accessTokensFile}
      '';
    in
    {
      nix.settings.trusted-users = [
        "root"
        "deploy"
      ];
      nix.extraOptions = "!include ${accessTokensFile}";

      users.groups.${runnerUser} = { };
      users.users.${runnerUser} = {
        isSystemUser = true;
        group = runnerUser;
        home = runnerDir;
      };
      systemd.tmpfiles.rules = [ "d ${runnerDir} 0755 ${runnerUser} ${runnerUser} -" ];

      systemd.services = lib.mkIf enabled {
        opnix-secrets.postStart = renderAccessToken;
        opnix-secrets-poll.postStart = renderAccessToken;
        "github-runner-${runnerName}" = {
          restartIfChanged = false;
          wants = [ "opnix-secrets.service" ];
          after = [ "opnix-secrets.service" ];
          serviceConfig = {
            ExecStartPre = lib.mkBefore [ "+${pkgs.coreutils}/bin/test -s ${accessTokensFile}" ];
            Restart = lib.mkForce "always";
            RestartSec = "10s";
            RestartSteps = 5;
            RestartMaxDelaySec = "5min";
          };
        };
      };

      services.github-runners.${runnerName} = {
        enable = enabled;
        name = runnerName;
        url = "https://github.com/RestartDK/dotfiles";
        tokenFile = secrets.runnerRegistrationToken;
        tokenType = "access";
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
