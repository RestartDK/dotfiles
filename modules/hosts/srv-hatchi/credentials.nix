{ inputs, ... }:
{
  flake.modules.nixos.srv-hatchi-credentials =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      refs = config.my.hatchi.infrastructure;
      reference = lib.mkOption { type = lib.types.strMatching "op://.+/.+/.+"; };
      opnix = inputs.opnix.packages.${pkgs.stdenv.hostPlatform.system}.default;
      # Relative names only. Preflight must never write an application's live path.
      manifest =
        references:
        pkgs.writeText "hatchi-credentials.json" (
          builtins.toJSON {
            secrets = lib.mapAttrsToList (path: value: {
              inherit path;
              reference = value;
              mode = "0400";
            }) references;
          }
        );
      allRefs =
        refs // lib.mapAttrs (_: secret: secret.reference) config.services.onepassword-secrets.secrets;
      cacheKey = lib.getExe config.my.hatchi.installCacheKey;
      runner = pkgs.writeShellApplication {
        name = "hatchi-runner-credentials";
        runtimeInputs = [
          pkgs.coreutils
          pkgs.curl
          pkgs.jq
        ];
        text = builtins.readFile ./runner-credentials.sh;
      };
      runtime = "/run/hatchi-credentials";
      refresh = pkgs.writeShellScript "hatchi-credentials" ''
        set -euo pipefail
        umask 077
        export PATH=${
          lib.makeBinPath [
            pkgs.coreutils
            pkgs.jq
          ]
        }
        if [[ $1 == check ]]; then
          config=${manifest allRefs}
          stage=$(mktemp -d /run/hatchi-preflight.XXXXXXXX)
        else
          config=${manifest refs}
          stage=$(mktemp -d ${runtime}/.stage.XXXXXXXX)
        fi
        trap 'rm -rf -- "$stage"' EXIT
        timeout 90 ${opnix}/bin/opnix secret --config "$config" --output "$stage" \
          --token-file ${lib.escapeShellArg config.services.onepassword-secrets.tokenFile}
        while read -r name; do
          test -s "$stage/$name" || { echo "Missing Hatchi credential: $name" >&2; exit 1; }
        done < <(jq -r '.secrets[].path' "$config")
        if [[ $1 == refresh ]]; then
          ${cacheKey} "$stage/cacheSigningKey"
        else
          ${cacheKey} --check "$stage/cacheSigningKey"
        fi
        ${lib.getExe runner} ${runtime} "$1" "$stage"
      '';
    in
    {
      options.my.hatchi.infrastructure = lib.mkOption {
        default = null;
        type = lib.types.nullOr (
          lib.types.submodule {
            options = {
              runnerRegistrationToken = reference;
              runnerAccessToken = reference;
              cacheSigningKey = reference;
            };
          }
        );
      };

      config = lib.mkIf (refs != null) {
        # The privileged prefix bypasses the runner sandbox; only the exchanged
        # short-lived token is handed to nixpkgs' registration scripts.
        systemd.services.github-runner-hatchi-deploy.serviceConfig.ExecStartPre = lib.mkBefore [
          "+${lib.getExe runner} ${runtime} register"
        ];
        system.preSwitchChecks.hatchi-credentials = ''
          ${refresh} check
        '';
        systemd.tmpfiles.rules = [ "d ${runtime} 0750 root github-runner -" ];
        systemd.services.hatchi-credentials = {
          description = "Refresh Hatchi runner and cache credentials from 1Password";
          wantedBy = [ "multi-user.target" ];
          wants = [ "network-online.target" ];
          after = [ "network-online.target" ];
          onSuccess = [ "github-runner-hatchi-deploy.service" ];
          serviceConfig = {
            Type = "oneshot";
            ExecStart = "${refresh} refresh";
            UMask = "0077";
            ProtectHome = true;
            ProtectSystem = "strict";
            ReadWritePaths = [
              runtime
              "/var/lib/nix-cache"
            ];
            PrivateTmp = true;
            NoNewPrivileges = true;
            TimeoutStartSec = "3min";
          };
        };
        systemd.timers.hatchi-credentials = {
          wantedBy = [ "timers.target" ];
          timerConfig.OnUnitInactiveSec = "1h";
        };
      };
    };
}
