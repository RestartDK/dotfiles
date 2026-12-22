{
  flake.modules.nixos.server-monitoring =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      inherit (config.services.prometheus.exporters) node blackbox;
      cfg = config.server.monitoring;
      probe = name: protocol: target: {
        job_name = name;
        metrics_path = "/probe";
        params = {
          module = [ protocol ];
          target = [ target ];
        };
        static_configs = [ { targets = [ "127.0.0.1:${toString blackbox.port}" ]; } ];
      };
      alert = name: expr: {
        alert = name;
        inherit expr;
        for = "2m";
      };
      list = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [ ];
      };
    in
    {
      options.server.monitoring = {
        units = list;
        mounts = list;
        http = lib.mkOption {
          type = lib.types.attrsOf lib.types.str;
          default = { };
        };
        tcp = lib.mkOption {
          type = lib.types.attrsOf lib.types.str;
          default = { };
        };
        backup = lib.mkEnableOption "verified backup age monitoring";
      };
      config = {
        services.prometheus = {
          enable = true;
          listenAddress = "127.0.0.1";
          retentionTime = "7d";
          extraFlags = [ "--storage.tsdb.retention.size=512MB" ];
          exporters.node = {
            enable = true;
            listenAddress = "127.0.0.1";
            enabledCollectors = [ "systemd" ] ++ lib.optional cfg.backup "textfile";
            extraFlags = lib.optional cfg.backup "--collector.textfile.directory=/var/lib/server-metrics";
          };
          exporters.blackbox = {
            enable = true;
            listenAddress = "127.0.0.1";
            configFile = pkgs.writeText "server-probes.yml" ''
              modules:
                http:
                  prober: http
                  timeout: 5s
                  http:
                    preferred_ip_protocol: ip4
                    valid_status_codes: [200]
                    follow_redirects: false
                tcp:
                  prober: tcp
                  timeout: 5s
            '';
          };
          scrapeConfigs = [
            {
              job_name = "node";
              static_configs = [ { targets = [ "127.0.0.1:${toString node.port}" ]; } ];
            }
          ]
          ++ lib.mapAttrsToList (name: probe name "http") cfg.http
          ++ lib.mapAttrsToList (name: probe name "tcp") cfg.tcp;
          ruleFiles = [
            (pkgs.writeText "server-rules.yml" (
              builtins.toJSON {
                groups = [
                  {
                    name = "server";
                    rules = [
                      (alert "ServerScrapeFailed" "up == 0")
                      (alert "ServerProbeFailed" "probe_success == 0")
                      (alert "ServerUnitFailed" ''node_systemd_unit_state{state="failed"} == 1'')
                      (alert "ServerDiskFilling" ''node_filesystem_avail_bytes{fstype!~"tmpfs|ramfs|squashfs"} / node_filesystem_size_bytes < 0.15'')
                    ]
                    ++ lib.optional cfg.backup (
                      alert "ServerRestoreOverdue" "absent(server_backup_verified_seconds) or time() - server_backup_verified_seconds > 108000"
                    )
                    ++ map (
                      unit:
                      let
                        metric = ''node_systemd_unit_state{name="${unit}",state="active"}'';
                      in
                      alert "ServerUnitInactive" "${metric} != 1 or absent(${metric})" // { labels = { inherit unit; }; }
                    ) cfg.units
                    ++ map (
                      mount:
                      alert "ServerMountMissing" ''absent(node_filesystem_size_bytes{mountpoint="${mount}"})''
                      // {
                        labels = { inherit mount; };
                      }
                    ) cfg.mounts;
                  }
                ];
              }
            ))
          ];
        };
      };
    };
}
