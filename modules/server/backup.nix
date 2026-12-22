{
  flake.modules.nixos.server-backup =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.server.backup;
      inherit (cfg) name;
      account = "${name}-restore";
      job = "${name}-backup";
      backup = pkgs.writeShellApplication {
        name = job;
        runtimeInputs = import ./_backup/tools.nix pkgs;
        inheritPath = false;
        text = ''
          ${builtins.readFile ./_backup/backup.sh}
          ${builtins.readFile ./_backup/database.sh}
          ${builtins.readFile ./_backup/native.sh}
          ${builtins.readFile cfg.inventoryCheck}
          native_backup ${
            lib.escapeShellArgs [
              name
              config.networking.hostName
              cfg.dataMount
            ]
          } "$@"
        '';
      };
    in
    {
      options.server.backup = {
        name = lib.mkOption {
          type = lib.types.strMatching "[a-z][a-z0-9-]*";
          description = "Prefix for backup units, paths, restore account and snapshot tags.";
        };
        dataMount = lib.mkOption {
          type = lib.types.str;
          default = "/srv/${name}";
          description = "Data volume whose ext4 UUID must match the private inventory.";
        };
        inventoryCheck = lib.mkOption {
          type = lib.types.path;
          description = "Shell library defining check_inventory for required application files and databases.";
        };
      };

      config = {
        systemd.tmpfiles.rules = [ "d /var/lib/server-metrics 0755 root root -" ];
        users.groups.${account} = { };
        users.users.${account} = {
          isSystemUser = true;
          group = account;
        };

        systemd.services.${job} = {
          description = "Back up ${name} and verify file and database recovery";
          wants = [ "network-online.target" ];
          after = [
            "network-online.target"
            "postgresql.service"
          ];
          serviceConfig = {
            Type = "oneshot";
            ExecStart = "${pkgs.coreutils}/bin/env -i HOME=/nonexistent LC_ALL=C ${lib.getExe backup} --native";
            UMask = "0077";
            TimeoutStartSec = "4h";
            PrivateTmp = true;
            ProtectSystem = "strict";
            ReadWritePaths = [
              "/var/lib/${name}"
              "/var/lib/server-metrics"
              "-/mnt/${job}"
            ];
            NoNewPrivileges = true;
            LimitCORE = 0;
          };
        };
        systemd.timers.${job} = {
          wantedBy = [ "timers.target" ];
          timerConfig = {
            OnCalendar = "*-*-* 02:00:00 UTC";
            RandomizedDelaySec = "30m";
            Persistent = true;
          };
        };
      };
    };
}
