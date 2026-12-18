let
  grafanaCredentials = [
    "grafanaKey"
    "grafanaPassword"
  ];
in
{
  hatchi.credentialNames = grafanaCredentials;

  flake.modules.nixos.srv-hatchi =
    { config, lib, ... }:
    let
      remote = config.my.hatchi.remoteNana;
    in
    {
      my.hatchi.dashboard.sites.grafana = {
        title = "Grafana";
        address = "127.0.0.1:${toString config.services.grafana.settings.server.http_port}";
        healthPath = "/api/health";
      };

      services.prometheus = {
        enable = true;
        enableReload = true;
        listenAddress = "127.0.0.1";
        globalConfig.scrape_interval = "15s";
        exporters.node = {
          enable = true;
          listenAddress = "127.0.0.1";
        };
        scrapeConfigs = [
          {
            job_name = "prometheus";
            static_configs = [ { targets = [ "127.0.0.1:${toString config.services.prometheus.port}" ]; } ];
          }
          {
            job_name = "hatchi-node";
            static_configs = [
              { targets = [ "127.0.0.1:${toString config.services.prometheus.exporters.node.port}" ]; }
            ];
          }
        ]
        ++ lib.optionals (remote != null) [
          {
            job_name = "srv-nana-node";
            static_configs = [ { targets = [ remote.nodeExporter ]; } ];
          }
        ];
      };
      services.onepassword-secrets.secrets = lib.genAttrs grafanaCredentials (
        name:
        lib.mkIf (config.my.hatchi.onepassword.references.${name} != null) {
          owner = "grafana";
          group = "grafana";
        }
      );
      services.grafana = {
        enable = true;
        settings = {
          server = {
            http_addr = "127.0.0.1";
            http_port = 3001;
            domain = "grafana.${config.my.domain}";
            root_url = "https://grafana.${config.my.domain}";
          };
          security = {
            cookie_secure = true;
            admin_user = "daniel";
            admin_password = "$__file{${config.my.hatchi.secretFiles.grafanaPassword}}";
            secret_key = "$__file{${config.my.hatchi.secretFiles.grafanaKey}}";
          };
          "auth.anonymous".enabled = false;
          analytics = {
            reporting_enabled = false;
            check_for_updates = false;
          };
        };
        provision = {
          enable = true;
          datasources.settings.datasources = [
            {
              name = "Prometheus";
              type = "prometheus";
              access = "proxy";
              url = "http://127.0.0.1:${toString config.services.prometheus.port}";
              isDefault = true;
            }
          ];
        };
      };
      services.caddy.virtualHosts."grafana.${config.my.domain}".extraConfig =
        "reverse_proxy 127.0.0.1:${toString config.services.grafana.settings.server.http_port}";
      my.hatchi.stateUnits = [
        "prometheus"
        "grafana"
      ];
    };
}
