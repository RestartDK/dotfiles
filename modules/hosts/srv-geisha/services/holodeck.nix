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
      secretKeys = {
        DATABASE_URL = "database-url";
        REDIS_URL = "redis-url";
        APP_SECRET_KEY = "app-secret-key";
        GOOGLE_CLIENT_ID = "google-client-id";
        GOOGLE_CLIENT_SECRET = "google-client-secret";
        OPENAI_API_KEY = "openai-api-key";
        ELEVENLABS_API_KEY = "elevenlabs-api-key";
      };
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
        }
        (lib.mkIf (cfg.enable || cfg.redis.enable) {
          sops.secrets."holodeck/redis-acl" = {
            sopsFile = ./holodeck.yaml;
            key = "redis-acl";
            restartUnits = [ "redis-holodeck.service" ];
          };
          geisha.redis.holodeck = {
            port = 13205;
            inherit (cfg.redis) appendOnly;
            aclFile = config.sops.secrets."holodeck/redis-acl".path;
          };
        })
        (lib.mkIf cfg.enable {
          sops.secrets = lib.mapAttrs' (
            _: key:
            lib.nameValuePair "holodeck/${key}" {
              inherit key;
              sopsFile = ./holodeck.yaml;
              restartUnits = [ "geisha-holodeck-backend.service" ];
            }
          ) secretKeys;
          geisha.apps.holodeck-backend = {
            package = packages.backend;
            executable = "backend";
            secretEnvironment = lib.mapAttrs (_: key: config.sops.secrets."holodeck/${key}".path) secretKeys;
            dependsOn = [
              "geisha-holodeck-postgres.service"
              "redis-holodeck.service"
            ];
            environment = {
              PORT = apiPort;
              CACHE_USE_REDIS = "true";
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
