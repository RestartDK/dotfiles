{ lib, pkgs }:
let
  data = import ./data.nix;
in
{
  # services.postgresql owns a single cluster and can initialize it. Here each
  # independent restore gets its own major, UID, socket, port and PGDATA. No initdb.
  postgres =
    name: package: port:
    let
      store = "${name}-postgres";
      id = "geisha-${store}";
      major = lib.versions.major package.version;
      auth = pkgs.writeText "${id}-hba.conf" ''
        local all all scram-sha-256
        host all all 127.0.0.1/32 scram-sha-256
      '';
    in
    {
      geisha.backup.postgres = [ name ];
      server.monitoring = {
        units = [ "${id}.service" ];
        tcp.${store} = "127.0.0.1:${toString port}";
      };
      users.groups.${id} = { };
      users.users.${id} = {
        isSystemUser = true;
        group = id;
      };
      systemd.services.${id} = lib.mkMerge [
        (data.restored store)
        {
          description = "${name} PostgreSQL ${major}";
          wantedBy = [ "multi-user.target" ];
          unitConfig.AssertFileNotEmpty = [ "${data.root}/${store}/PG_VERSION" ];
          preStart = ''
            test "$(cat /run/${id}/data/PG_VERSION)" = ${major}
          '';
          serviceConfig = {
            Type = "notify";
            User = id;
            Group = id;
            RuntimeDirectory = id;
            BindPaths = [ "${data.root}/${store}:/run/${id}/data" ];
            ExecStart = "${package}/bin/postgres -D /run/${id}/data -h 127.0.0.1 -p ${toString port} -k /run/${id} -c hba_file=${auth}";
            KillMode = "mixed";
            KillSignal = "SIGINT";
            TimeoutStartSec = "infinity";
            TimeoutStopSec = "infinity";
            Restart = "on-failure";
            RestartSec = 5;
            PrivateTmp = true;
            PrivateDevices = true;
            NoNewPrivileges = true;
            ProtectSystem = "strict";
            ProtectHome = true;
            CapabilityBoundingSet = "";
            UMask = "0077";
          };
        }
      ];
    };

  redis =
    name: port: appendOnly:
    let
      store = "${name}-redis";
      id = "redis-${name}";
      dir = "/run/${id}/data";
    in
    {
      geisha.backup.redis = [ name ];
      server.monitoring = {
        units = [ "${id}.service" ];
        tcp.${store} = "127.0.0.1:${toString port}";
      };
      services.redis.servers.${name} = {
        enable = true;
        inherit port appendOnly;
        bind = "127.0.0.1";
        unixSocket = null;
        settings = {
          dir = lib.mkForce dir;
          aclfile = "/run/credentials/${id}.service/users.acl";
        };
      };
      systemd.services.${id} = lib.mkMerge [
        data.secrets
        (data.restored store)
        {
          unitConfig.AssertFileNotEmpty = [
            "${data.root}/${store}/dump.rdb"
          ]
          ++ lib.optional appendOnly "${data.root}/${store}/appendonlydir/appendonly.aof.manifest";
          unitConfig.AssertPathExists = lib.mkIf (!appendOnly) [
            "!${data.root}/${store}/appendonlydir"
            "!${data.root}/${store}/appendonly.aof"
          ];
          serviceConfig = {
            LoadCredential = [ "users.acl:${data.runtime}/${store}.acl" ];
            BindPaths = [ "${data.root}/${store}:${dir}" ];
          };
          postStart = ''
            response=$(${pkgs.redis}/bin/redis-cli -h 127.0.0.1 -p ${toString port} ping)
            [[ $response = NOAUTH* ]]
          '';
        }
      ];
    };
}
