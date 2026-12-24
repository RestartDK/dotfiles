{ config, lib, ... }:
let
  inherit (config.flake.modules) nixos;
  inherit (lib) mkOption types;
  postgresUnit = name: "geisha-${name}-postgres";
  redisUnit = name: "redis-${name}";
  port = mkOption { type = types.port; };
in
{
  flake.modules.nixos.srv-geisha =
    { config, ... }:
    let
      inherit (config.geisha) postgres redis;
      monitor =
        kind:
        lib.mapAttrs' (name: store: lib.nameValuePair "${name}-${kind}" "127.0.0.1:${toString store.port}");
    in
    {
      imports = [ nixos.geisha-stores ];
      geisha.backup = {
        postgres = builtins.attrNames postgres;
        redis = builtins.attrNames redis;
      };
      server.monitoring = {
        units =
          lib.mapAttrsToList (name: _: "${postgresUnit name}.service") postgres
          ++ lib.mapAttrsToList (name: _: "${redisUnit name}.service") redis;
        tcp = monitor "postgres" postgres // monitor "redis" redis;
      };
    };

  flake.modules.nixos.geisha-stores =
    { config, pkgs, ... }:
    let
      inherit (config.geisha)
        dataRoot
        postgres
        redis
        ;
      byUnit = unit: f: lib.mapAttrs' (name: store: lib.nameValuePair (unit name) (f name store));
      # services.postgresql owns a single cluster and can initialize it. Here each
      # independent restore gets its own major, UID, socket, port and PGDATA. No initdb.
      cluster =
        name: store:
        let
          id = postgresUnit name;
          dir = "${dataRoot}/${name}-postgres";
          major = lib.versions.major store.package.version;
          auth = pkgs.writeText "${id}-hba.conf" ''
            local all all scram-sha-256
            host all all 127.0.0.1/32 scram-sha-256
          '';
        in
        {
          description = "${name} PostgreSQL ${major}";
          wantedBy = [ "multi-user.target" ];
          unitConfig.AssertFileNotEmpty = [ "${dir}/PG_VERSION" ];
          preStart = ''
            test "$(cat /run/${id}/data/PG_VERSION)" = ${major}
          '';
          serviceConfig = {
            Type = "notify";
            User = id;
            Group = id;
            RuntimeDirectory = id;
            BindPaths = [ "${dir}:/run/${id}/data" ];
            ExecStart = "${store.package}/bin/postgres -D /run/${id}/data -h 127.0.0.1 -p ${toString store.port} -k /run/${id} -c hba_file=${auth}";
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
        };
      redisService =
        name: store:
        let
          dir = "${dataRoot}/${name}-redis";
        in
        {
          unitConfig.AssertFileNotEmpty = [
            "${dir}/dump.rdb"
          ]
          ++ lib.optional store.appendOnly "${dir}/appendonlydir/appendonly.aof.manifest";
          unitConfig.AssertPathExists = lib.mkIf (!store.appendOnly) [
            "!${dir}/appendonlydir"
            "!${dir}/appendonly.aof"
          ];
          serviceConfig = {
            LoadCredential = [ "users.acl:${store.aclFile}" ];
            BindPaths = [ "${dir}:/run/${redisUnit name}/data" ];
          };
          postStart = ''
            response=$(${pkgs.redis}/bin/redis-cli -h 127.0.0.1 -p ${toString store.port} ping)
            [[ $response = NOAUTH* ]]
          '';
        };
    in
    {
      imports = [ nixos.geisha-unit-policy ];
      options.geisha = {
        postgres = mkOption {
          type = types.attrsOf (
            types.submodule {
              options = {
                inherit port;
                package = mkOption { type = types.package; };
              };
            }
          );
          default = { };
          description = "Restored PostgreSQL clusters keyed by application.";
        };
        redis = mkOption {
          type = types.attrsOf (
            types.submodule {
              options = {
                inherit port;
                appendOnly = mkOption { type = types.bool; };
                aclFile = mkOption { type = types.strMatching "/run/secrets/.+"; };
              };
            }
          );
          default = { };
          description = "Restored Redis instances keyed by application.";
        };
      };
      config = {
        users.groups = byUnit postgresUnit (_: _: { }) postgres;
        users.users = byUnit postgresUnit (name: _: {
          isSystemUser = true;
          group = postgresUnit name;
        }) postgres;
        geisha.unitPolicy =
          byUnit postgresUnit (name: _: { restored = "${name}-postgres"; }) postgres
          // byUnit redisUnit (name: _: {
            restored = "${name}-redis";
            secrets = true;
          }) redis;
        systemd.services = byUnit postgresUnit cluster postgres // byUnit redisUnit redisService redis;
        services.redis.servers = lib.mapAttrs (name: store: {
          enable = true;
          inherit (store) port appendOnly;
          bind = "127.0.0.1";
          unixSocket = null;
          settings = {
            dir = lib.mkForce "/run/${redisUnit name}/data";
            aclfile = "/run/credentials/${redisUnit name}.service/users.acl";
          };
        }) redis;
      };
    };
}
