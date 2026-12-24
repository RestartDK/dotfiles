{ inputs, ... }:
{
  flake.modules.nixos.srv-geisha =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.geisha.holodeck;
      packages = inputs.holodeck.packages.x86_64-linux;
      apiPort = "13102";
      webPort = "13103";
      api = "api.holodeck.danielkumlin.com";
      web = "holodeck.danielkumlin.com";
    in
    {
      options.geisha.holodeck = {
        enable = lib.mkEnableOption "holodeck on Geisha";
        postgres.enable = lib.mkEnableOption "the restored PostgreSQL cluster without application writers";
        redis.enable = lib.mkEnableOption "the restored Redis instance without application writers";
        redis.appendOnly = lib.mkEnableOption "loading the restored multipart AOF instead of RDB alone";
      };
      config = lib.mkMerge [
        {
          geisha.postgres.holodeck = lib.mkIf (cfg.enable || cfg.postgres.enable) {
            package = pkgs.postgresql_15;
            port = 13202;
          };
          geisha.redis.holodeck = lib.mkIf (cfg.enable || cfg.redis.enable) {
            port = 13205;
            inherit (cfg.redis) appendOnly;
          };
        }
        (lib.mkIf cfg.enable {
          geisha.apps.holodeck-backend = {
            package = packages.backend;
            executable = "backend";
            envFile = true;
            dependsOn = [
              "geisha-holodeck-postgres.service"
              "redis-holodeck.service"
            ];
            environment = {
              PORT = apiPort;
              SESSION_COOKIE_SECURE = "true";
              WEBAPP_ORIGIN = "https://${web}";
              BACKEND_PUBLIC_URL = "https://${api}";
              OTEL_SDK_DISABLED = "true";
            };
            healthUrl = "http://127.0.0.1:${apiPort}/health";
          };
          geisha.apps.holodeck-webapp = {
            package = packages.webapp;
            executable = "webapp";
            environment = {
              PORT = webPort;
              BACKEND_PROXY_TARGET = "http://127.0.0.1:${apiPort}";
            };
            healthUrl = "http://127.0.0.1:${webPort}/api/health";
          };
          geisha.sites = {
            ${api} = {
              visibility = lib.mkDefault "public";
              extraConfig = "reverse_proxy 127.0.0.1:${apiPort}";
            };
            ${web} = {
              visibility = lib.mkDefault "public";
              extraConfig = "reverse_proxy 127.0.0.1:${webPort}";
            };
          };
        })
      ];
    };
}
