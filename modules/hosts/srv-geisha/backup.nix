let
  tools = pkgs: [
    pkgs.postgresql_18
    pkgs.redis
    pkgs.restic
  ];
  script = ./_backup/backup.py;
in
{
  flake.modules.nixos.srv-geisha =
    { pkgs, ... }:
    {
      users.groups.geisha-restore = { };
      users.users.geisha-restore = {
        isSystemUser = true;
        group = "geisha-restore";
      };

      systemd.services.geisha-backup = {
        description = "Back up Geisha and verify application and database recovery";
        wants = [ "network-online.target" ];
        requires = [
          "geisha-data.service"
          "opnix-secrets.service"
        ];
        after = [
          "geisha-data.service"
          "opnix-secrets.service"
          "network-online.target"
          "postgresql.service"
        ];
        bindsTo = [ "srv-geisha.mount" ];
        path = (tools pkgs) ++ [ pkgs.util-linux ];
        serviceConfig = {
          Type = "oneshot";
          ExecStart = "${pkgs.python3}/bin/python3 -I ${script} --native";
          UMask = "0077";
          TimeoutStartSec = "4h";
          PrivateTmp = true;
          ProtectSystem = "strict";
          ReadWritePaths = [
            "/var/lib/geisha"
            "-/mnt/geisha-backup"
          ];
          NoNewPrivileges = true;
          LimitCORE = 0;
        };
      };

      systemd.timers.geisha-backup = {
        wantedBy = [ "timers.target" ];
        timerConfig = {
          OnCalendar = "*-*-* 02:00:00 UTC";
          RandomizedDelaySec = "30m";
          Persistent = true;
        };
      };
    };

  perSystem =
    { pkgs, lib, ... }:
    {
      checks = lib.optionalAttrs pkgs.stdenv.hostPlatform.isLinux {
        srv-geisha-backup = pkgs.runCommand "srv-geisha-backup" { nativeBuildInputs = tools pkgs; } ''
          ${pkgs.python3}/bin/python3 -I ${../../../tests/srv-geisha/backup.py} ${script}
          touch "$out"
        '';
      };
    };
}
