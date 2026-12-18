{
  flake.modules.nixos.srv-hatchi-onepassword =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.my.hatchi.onepassword;
      enabled = lib.any (reference: reference != null) (builtins.attrValues cfg.references);
      paths = config.services.onepassword-secrets.secretPaths;
      references = {
        cloudflare = null;
        adguardPasswordHash = null;
        adguardGlanceAuth = null;
        couchdbAdmin = null;
        glanceKey = null;
        glancePassword = null;
        grafanaKey = null;
        grafanaPassword = null;
        homelabSshKey = null;
        minifluxAdmin = null;
        nextcloudPassword = null;
        qbittorrentPasswordHash = null;
        runnerAccessToken = null;
        runnerRegistrationToken = null;
        cacheSigningKey = null;
        mangyEnv = null;
        minifluxApiKey = null;
        wifiPsk = null;
      };
      adguardConfig = pkgs.writeText "AdGuardHome.yaml" (
        builtins.toJSON config.services.adguardhome.settings
      );
      qbittorrentConfig = pkgs.writeText "qBittorrent.conf" (
        lib.generators.toINI { } config.services.qbittorrent.serverConfig
      );
      wifiSecrets = pkgs.writeText "wpa-secrets.conf" "wifi_psk=@hatchi-wifi-psk@\n";
      secretOverrides = {
        homelabSshKey = {
          path = "/run/onepassword-ssh/id_ed25519";
          owner = config.my.host.userName;
          group = "users";
        };
      };
    in
    {
      options.my.hatchi.onepassword = {
        tokenFile = lib.mkOption {
          type = lib.types.nullOr (lib.types.strMatching "/[a-zA-Z0-9._/-]+");
          default = null;
          description = "Runtime service-account token file.";
        };
        references = lib.mapAttrs (
          _: reference:
          lib.mkOption {
            type = lib.types.nullOr (lib.types.strMatching "op://.+/.+/.+");
            default = reference;
            description = "1Password field reference for the credential in the format its service expects.";
          }
        ) references;
      };

      config = lib.mkMerge [
        {
          assertions = [
            {
              assertion = cfg.tokenFile == null || !(lib.hasPrefix "${builtins.storeDir}/" cfg.tokenFile);
              message = "Hatchi's 1Password token must be provisioned outside the Nix store";
            }
          ]
          ++ lib.mapAttrsToList (name: reference: {
            assertion = reference != null;
            message = "Hatchi 1Password reference ${name} must be provisioned before enabling this provider";
          }) cfg.references;
        }
        (lib.mkIf enabled {
          users.groups.wpa_supplicant = { };
          services.onepassword-secrets = {
            enable = true;
            outputDir = "/run/hatchi-onepassword";
            systemdIntegration = {
              enable = true;
              restartOnChange = false;
              changeDetection.enable = false;
              polling = {
                enable = true;
                interval = "1h";
              };
            };
            secrets = lib.mapAttrs (
              name: reference:
              {
                inherit reference;
                mode = "0400";
                owner = if lib.hasPrefix "grafana" name then "grafana" else "root";
                group = if lib.hasPrefix "grafana" name then "grafana" else "root";
              }
              // (secretOverrides.${name} or { })
            ) (lib.filterAttrs (_: reference: reference != null) cfg.references);
          };
          systemd.services.opnix-secrets-poll = {
            after = [ "opnix-secrets.service" ];
            serviceConfig.ExecStartPre = "${pkgs.coreutils}/bin/test -s ${config.services.onepassword-secrets.tokenFile}";
          };
          systemd.services.opnix-secrets = {
            after = [
              "dhcpcd.service"
              "tailscaled.service"
            ];
            path = [
              pkgs.coreutils
              pkgs.dig
              pkgs.gnugrep
            ];
            preStart = ''
              test -s ${lib.escapeShellArg config.services.onepassword-secrets.tokenFile}
              for attempt in $(seq 1 60); do
                if dig +short +time=3 +tries=1 my.1password.com | grep -qE '^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$'; then
                  break
                fi
                sleep 3
              done
            '';
            postStart = lib.concatMapStringsSep "\n" (path: "test -s ${lib.escapeShellArg path}") (
              builtins.attrValues paths
            );
            unitConfig = {
              StartLimitBurst = lib.mkForce 10;
              StartLimitIntervalSec = lib.mkForce "10min";
            };
            serviceConfig.RestartSec = lib.mkForce "20s";
          };
          systemd.services.hatchi-secret-files = {
            description = "Substitute Hatchi password hashes into declared configuration";
            wantedBy = [ "multi-user.target" ];
            requires = [ "opnix-secrets.service" ];
            after = [ "opnix-secrets.service" ];
            partOf = [ "opnix-secrets.service" ];
            serviceConfig = {
              Type = "oneshot";
              RemainAfterExit = true;
              RuntimeDirectory = "hatchi-secrets";
              RuntimeDirectoryMode = "0710";
              Group = "wpa_supplicant";
              UMask = "0077";
              PrivateTmp = true;
              ProtectSystem = "strict";
              ProtectHome = true;
              ReadWritePaths = [ "/run/hatchi-secrets" ];
              NoNewPrivileges = true;
            };
            script = ''
              ${pkgs.coreutils}/bin/install -m400 ${adguardConfig} /run/hatchi-secrets/AdGuardHome.yaml
              ${pkgs.replace-secret}/bin/replace-secret '@hatchi-adguard-hash@' ${paths.adguardPasswordHash} /run/hatchi-secrets/AdGuardHome.yaml
              ${pkgs.coreutils}/bin/install -m400 ${qbittorrentConfig} /run/hatchi-secrets/qBittorrent.conf
              ${pkgs.replace-secret}/bin/replace-secret '@hatchi-qbittorrent-hash@' ${paths.qbittorrentPasswordHash} /run/hatchi-secrets/qBittorrent.conf
              ${pkgs.coreutils}/bin/install -g wpa_supplicant -m640 ${wifiSecrets} /run/hatchi-secrets/wpa-secrets.conf
              ${pkgs.replace-secret}/bin/replace-secret '@hatchi-wifi-psk@' ${paths.wifiPsk} /run/hatchi-secrets/wpa-secrets.conf
            '';
          };
        })
      ];
    };

}
