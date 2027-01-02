{ config, inputs, ... }:
let
  inherit (config.flake.modules) nixos;
in
{
  flake.modules.nixos = {
    holodeck =
      {
        config,
        lib,
        pkgs,
        ...
      }:
      let
        inherit (lib) mkOption types;
        cfg = config.services.holodeck;
        packages = inputs.holodeck.packages.${pkgs.stdenv.hostPlatform.system};
        origin = types.strMatching "https?://[[:alnum:].-]+(:[0-9]+)?";
        backend = "http://127.0.0.1:${toString cfg.port}";
      in
      {
        imports = [ nixos.native-apps ];
        options.services.holodeck = {
          enable = lib.mkEnableOption "Holodeck";
          port = mkOption { type = types.port; };
          webPort = mkOption { type = types.port; };
          publicOrigin = mkOption { type = origin; };
          webappOrigin = mkOption { type = origin; };
          secureCookies = mkOption {
            type = types.bool;
            default = true;
          };
          telemetry = lib.mkEnableOption "Holodeck OpenTelemetry";
          secretFiles =
            lib.genAttrs [
              "DATABASE_URL"
              "REDIS_URL"
              "APP_SECRET_KEY"
              "GOOGLE_CLIENT_ID"
              "GOOGLE_CLIENT_SECRET"
              "OPENAI_API_KEY"
            ] (_: mkOption { type = types.strMatching "/[^[:space:]:]+"; })
            // {
              ELEVENLABS_API_KEY = mkOption {
                type = types.nullOr (types.strMatching "/[^[:space:]:]+");
                default = null;
              };
            };
        };
        config = lib.mkIf cfg.enable {
          assertions = [
            {
              assertion = cfg.port != cfg.webPort;
              message = "Holodeck API and webapp need distinct ports.";
            }
          ];
          server.apps.holodeck-backend = {
            package = packages.backend;
            executable = "backend";
            secretEnvironment = lib.filterAttrs (_: path: path != null) cfg.secretFiles;
            environment = {
              PORT = toString cfg.port;
              CACHE_USE_REDIS = "true";
              SESSION_COOKIE_SECURE = lib.boolToString cfg.secureCookies;
              WEBAPP_ORIGIN = cfg.webappOrigin;
              BACKEND_PUBLIC_URL = cfg.publicOrigin;
              OTEL_SDK_DISABLED = lib.boolToString (!cfg.telemetry);
            };
            healthUrl = "${backend}/health";
          };
          server.apps.holodeck-webapp = {
            package = packages.webapp;
            executable = "webapp";
            environment = {
              PORT = toString cfg.webPort;
              BACKEND_PROXY_TARGET = backend;
            };
            healthUrl = "http://127.0.0.1:${toString cfg.webPort}/api/health";
          };
        };
      };

    srv-geisha =
      {
        config,
        lib,
        pkgs,
        ...
      }:
      let
        cfg = config.geisha.holodeck;
        app = config.services.holodeck;
        api = "api.holodeck.danielkumlin.com";
        web = "holodeck.danielkumlin.com";
        secretKeys = {
          DATABASE_URL = "database-url";
          REDIS_URL = "redis-url";
          APP_SECRET_KEY = "app-secret-key";
          GOOGLE_CLIENT_ID = "google-client-id";
          GOOGLE_CLIENT_SECRET = "google-client-secret";
          OPENAI_API_KEY = "openai-api-key";
        }
        // lib.optionalAttrs cfg.textToSpeech {
          ELEVENLABS_API_KEY = "elevenlabs-api-key";
        };
      in
      {
        imports = [ nixos.holodeck ];
        options.geisha.holodeck = {
          enable = lib.mkEnableOption "holodeck on Geisha";
          textToSpeech = lib.mkEnableOption "ElevenLabs speech synthesis";
          postgres.enable = lib.mkEnableOption "the restored PostgreSQL cluster without application writers";
          redis.enable = lib.mkEnableOption "the restored Redis instance without application writers";
          redis.appendOnly = lib.mkEnableOption "loading the restored multipart AOF instead of RDB alone";
        };
        config = lib.mkMerge [
          {
            services.holodeck.enable = cfg.enable;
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
            services.holodeck = {
              port = lib.mkDefault 13102;
              webPort = lib.mkDefault 13103;
              webappOrigin = "https://${web}";
              publicOrigin = "https://${api}";
              secretFiles = lib.mapAttrs (_: key: config.sops.secrets."holodeck/${key}".path) secretKeys;
            };
            server.apps.holodeck-backend.dependsOn = [
              "geisha-holodeck-postgres.service"
              "redis-holodeck.service"
            ];
            geisha.sites = {
              ${api} = {
                visibility = lib.mkDefault "public";
                extraConfig = "reverse_proxy 127.0.0.1:${toString app.port}";
              };
              ${web} = {
                visibility = lib.mkDefault "public";
                extraConfig = "reverse_proxy 127.0.0.1:${toString app.webPort}";
              };
            };
          })
        ];
      };
  };
}
