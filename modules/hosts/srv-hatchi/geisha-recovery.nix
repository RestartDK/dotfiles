{ config, lib, ... }:
let
  inherit (config.flake.modules) nixos;
  inherit (config.private) hosts;
  # The private input must deliberately opt in. Absent references neither change
  # Hatchi's closure nor add a dependency on Geisha's NixOS configuration.
  references = config.private.geishaRecovery or null;
  receiver =
    refs:
    { config, ... }:
    let
      files = config.services.onepassword-secrets.secretPaths;
      shared = reference: {
        inherit reference;
        owner = "root";
        group = "restic";
        mode = "0440";
      };
      provision = {
        requires = [ "opnix-secrets.service" ];
        after = [ "opnix-secrets.service" ];
      };
    in
    {
      imports = [ nixos.geisha-recovery ];
      services.onepassword-secrets.secrets = {
        geishaRestAuth = shared refs.htpasswd;
        geishaRestCert = shared refs.cert;
        geishaRestKey = shared refs.key;
        geishaRecoveryPassword = {
          reference = refs.password;
          owner = "root";
          group = "root";
          mode = "0400";
        };
      };
      geishaReceiver = {
        address = hosts.hatchi.tailnet;
        clientAddress = hosts.geisha.tailnet;
        htpasswdFile = files.geishaRestAuth;
        certFile = files.geishaRestCert;
        keyFile = files.geishaRestKey;
        passwordFile = files.geishaRecoveryPassword;
      };
      systemd.services = lib.genAttrs [
        "restic-rest-server"
        "geisha-verify"
        "geisha-migration@"
        "geisha-prune"
      ] (_: provision);
    };
in
{
  flake.modules.nixos.srv-hatchi-production.imports = lib.optional (references != null) (
    receiver references
  );
  flake.modules.nixos.geisha-recovery =
    { config, pkgs, ... }:
    let
      scratch = "/srv/geisha-drills";
      repo = "/srv/restic/geisha";
      metrics = "/var/lib/geisha-recovery-metrics";
      verify = pkgs.writeShellApplication {
        name = "geisha-verify";
        runtimeInputs = import ../../server/_backup/tools.nix pkgs;
        inheritPath = false;
        text = ''
          ${builtins.readFile ../../server/_backup/backup.sh}
          ${builtins.readFile ../../server/_backup/database.sh}
          ${builtins.readFile ../srv-geisha/_backup/check.sh}
          ${builtins.readFile ./_restic/verify.sh}
          verify_geisha "$@"
        '';
      };
      mounted = {
        RequiresMountsFor = [ "/srv" ];
        AssertPathIsMountPoint = "/srv";
      };
      isolation = {
        Type = "oneshot";
        TimeoutStartSec = "4h";
        UMask = "0077";
        PrivateNetwork = true;
        PrivateTmp = true;
        PrivateDevices = true;
        ProtectHome = true;
        ProtectSystem = "strict";
        NoNewPrivileges = true;
        LimitCORE = 0;
        LoadCredential = "password:${config.geishaReceiver.passwordFile}";
        StandardError = "null";
        StandardOutput = "null";
      };
      drill = args: {
        description = "Restore and test a Geisha snapshot on isolated local database sockets";
        unitConfig = mounted;
        requires = [ "geisha-drill-storage.service" ];
        after = [ "geisha-drill-storage.service" ];
        serviceConfig = isolation // {
          ExecStart = "${lib.getExe verify}${args}";
          ReadWritePaths = [
            scratch
            metrics
          ];
          InaccessiblePaths = [ "-/run/hatchi-onepassword" ];
          RestrictAddressFamilies = [ "AF_UNIX" ];
        };
      };
      timer = schedule: {
        wantedBy = [ "timers.target" ];
        timerConfig = {
          OnCalendar = schedule;
          Persistent = true;
        };
      };
    in
    {
      imports = [ nixos.geisha-rest-server ];
      options.geishaReceiver.passwordFile = lib.mkOption {
        type = lib.types.strMatching "/run/[a-zA-Z0-9_./-]+";
        description = "Root-only independent Restic recovery password on Hatchi.";
      };
      config = {
        users.groups.geisha-restore = { };
        users.users.geisha-restore = {
          isSystemUser = true;
          group = "geisha-restore";
        };
        systemd.services = {
          geisha-drill-storage = {
            unitConfig = mounted;
            serviceConfig.Type = "oneshot";
            script = ''
              install -d -o root -g root -m 0711 ${scratch}
              install -d -o root -g root -m 0755 ${metrics}
            '';
          };
          "geisha-migration@" = drill " %i";
          geisha-verify = drill "";
          # Only Hatchi can prune. Never group by paths: the export directory
          # changes each run. The two migration tags must survive native pruning.
          geisha-prune = {
            unitConfig = mounted;
            requires = [ "geisha-verify.service" ];
            after = [ "geisha-verify.service" ];
            serviceConfig = isolation // {
              User = "restic";
              ReadWritePaths = [ repo ];
            };
            path = [
              pkgs.restic
              pkgs.util-linux
            ];
            script = ''
              exec flock -n ${repo} restic --no-cache --password-file "$CREDENTIALS_DIRECTORY/password" \
                -r ${repo} forget --host srv-geisha --tag geisha-native --group-by host,tags \
                --keep-within 30d --keep-monthly 12 --prune
            '';
          };
        };
        systemd.timers.geisha-verify = timer "*-*-* 06:00:00 UTC";
        systemd.timers.geisha-prune = timer "Sun *-*-* 10:00:00 UTC";
        services.prometheus = {
          exporters.node = {
            enabledCollectors = [
              "textfile"
              "systemd"
            ];
            extraFlags = [ "--collector.textfile.directory=${metrics}" ];
          };
          ruleFiles = [
            (pkgs.writeText "geisha-recovery.yml" (
              builtins.toJSON {
                groups = [
                  {
                    name = "geisha-recovery";
                    rules = [
                      {
                        alert = "GeishaRecoveryOverdue";
                        expr = "absent(geisha_restored_snapshot_seconds) or time() - geisha_restored_snapshot_seconds > 108000";
                        for = "2m";
                      }
                      {
                        alert = "GeishaRecoveryFailed";
                        expr = ''node_systemd_unit_state{name=~"(geisha-verify|geisha-prune|restic-rest-server).service",state="failed"} == 1'';
                        for = "2m";
                      }
                    ];
                  }
                ];
              }
            ))
          ];
        };
      };
    };

}
