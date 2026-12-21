{
  flake.modules.nixos.srv-geisha =
    { config, pkgs, ... }:
    let
      node = config.services.prometheus.exporters.node;
      metrics = "/run/geisha-metrics";
    in
    {
      services.prometheus = {
        enable = true;
        listenAddress = "127.0.0.1";
        retentionTime = "7d";
        extraFlags = [ "--storage.tsdb.retention.size=512MB" ];
        exporters.node = {
          enable = true;
          listenAddress = "127.0.0.1";
          enabledCollectors = [
            "systemd"
            "textfile"
          ];
          extraFlags = [ "--collector.textfile.directory=${metrics}" ];
        };
        scrapeConfigs = [
          {
            job_name = "geisha";
            static_configs = [ { targets = [ "127.0.0.1:${toString node.port}" ]; } ];
          }
        ];
        rules = [
          ''
            groups:
              - name: geisha
                rules:
                  - alert: GeishaHealthFailed
                    expr: up{job="geisha"} == 0 or absent(geisha_healthy) or geisha_healthy == 0 or time() - node_textfile_mtime_seconds{file=~".*health.prom"} > 300
                    for: 2m
                  - alert: GeishaRestoreOverdue
                    expr: absent(geisha_backup_verified_seconds) or time() - geisha_backup_verified_seconds > 108000
                  - alert: GeishaDiskFilling
                    expr: node_filesystem_avail_bytes{mountpoint=~"/|/srv/geisha"} / node_filesystem_size_bytes < 0.15
                    for: 5m
                  - alert: GeishaUnitFailed
                    expr: node_systemd_unit_state{state="failed"} == 1
                    for: 2m
          ''
        ];
      };
      systemd.timers.geisha-health = {
        wantedBy = [ "timers.target" ];
        timerConfig = {
          OnBootSec = "2m";
          OnUnitActiveSec = "1m";
        };
      };
      systemd.services.geisha-health = {
        path = [
          pkgs.curl
          pkgs.systemd
          pkgs.util-linux
          pkgs.tailscale
        ];
        serviceConfig = {
          Type = "oneshot";
          RuntimeDirectory = "geisha-metrics";
          RuntimeDirectoryPreserve = "yes";
          ProtectSystem = "strict";
          ProtectHome = true;
          NoNewPrivileges = true;
          TimeoutStartSec = "30s";
        };
        script = ''
          healthy=1
          for service in sshd tailscaled caddy opnix-secrets geisha-data prometheus; do
            systemctl is-active --quiet "$service.service" || healthy=0
          done
          mountpoint -q /srv/geisha || healthy=0
          tailscale ip -4 > /dev/null || healthy=0
          curl -fs --max-time 5 http://localhost:9080/healthz > /dev/null || healthy=0
          verified=$(stat -c %Y /var/lib/geisha/backup-success 2>/dev/null || echo 0)
          {
            echo "geisha_healthy $healthy"
            echo "geisha_backup_verified_seconds $verified"
          } > ${metrics}/health.tmp
          mv ${metrics}/health.{tmp,prom}
          test "$healthy" -eq 1
        '';
      };
    };
}
