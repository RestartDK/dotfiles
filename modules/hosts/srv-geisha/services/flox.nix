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
      cfg = config.geisha.flox;
      packages = inputs.flox.packages.x86_64-linux;
      api = "api.flox.danielkumlin.com";
      apiPort = "13104";
      mlPort = "13105";
      ml = "http://127.0.0.1:${mlPort}";
      backendKeys = {
        OPENAI_API_KEY = "openai-api-key";
        ESCALATION_PHONE_NUMBER = "escalation-phone-number";
        ELEVENLABS_API_KEY = "elevenlabs-api-key";
        ELEVENLABS_AGENT_ID = "elevenlabs-agent-id";
        ELEVENLABS_PHONE_NUMBER_ID = "elevenlabs-phone-number-id";
        ELEVENLABS_WEBHOOK_SECRET = "elevenlabs-webhook-secret";
      };
      dependencies = [
        "geisha-flox-postgres.service"
        "redis-flox.service"
        "geisha-flox-ml.service"
      ];
    in
    {
      options.geisha.flox = {
        enable = lib.mkEnableOption "flox on Geisha";
        postgres.enable = lib.mkEnableOption "the restored PostgreSQL cluster without application writers";
        redis.enable = lib.mkEnableOption "the restored Redis instance without application writers";
        redis.appendOnly = lib.mkEnableOption "loading the restored multipart AOF instead of RDB alone";
        worker.enable = lib.mkEnableOption "the Flox queue consumer after draining the previous worker";
        classifier.enable = lib.mkEnableOption "the single restored Flox beat scheduler";
        simulator.enable = lib.mkEnableOption "Flox telemetry injection";
      };
      config = lib.mkMerge [
        {
          geisha.postgres.flox = lib.mkIf (cfg.enable || cfg.postgres.enable) {
            package = pkgs.postgresql_15;
            port = 13203;
          };
          sops.secrets."flox/database-url" = lib.mkIf (cfg.enable || cfg.worker.enable) {
            sopsFile = ./flox.yaml;
            key = "database-url";
            restartUnits =
              lib.optional cfg.enable "geisha-flox-backend.service"
              ++ lib.optional cfg.worker.enable "geisha-flox-worker.service";
          };
          sops.secrets."flox/redis-url" = lib.mkIf (cfg.worker.enable || cfg.classifier.enable) {
            sopsFile = ./flox.yaml;
            key = "redis-url";
            restartUnits =
              lib.optional cfg.worker.enable "geisha-flox-worker.service"
              ++ lib.optional cfg.classifier.enable "geisha-flox-classifier.service";
          };
          assertions = [
            {
              assertion = (cfg.classifier.enable || cfg.simulator.enable || cfg.worker.enable) -> cfg.enable;
              message = "Flox producers and consumers require the restored Flox backend.";
            }
          ];
        }
        (lib.mkIf (cfg.enable || cfg.redis.enable) {
          sops.secrets."flox/redis-acl" = {
            sopsFile = ./flox.yaml;
            key = "redis-acl";
            restartUnits = [ "redis-flox.service" ];
          };
          geisha.redis.flox = {
            port = 13206;
            inherit (cfg.redis) appendOnly;
            aclFile = config.sops.secrets."flox/redis-acl".path;
          };
        })
        (lib.mkIf cfg.enable {
          sops.secrets = lib.mapAttrs' (
            _: key:
            lib.nameValuePair "flox/${key}" {
              inherit key;
              sopsFile = ./flox.yaml;
              restartUnits = [ "geisha-flox-backend.service" ];
            }
          ) backendKeys;
          geisha.apps.flox-backend = {
            package = packages.backend;
            executable = "backend";
            secretEnvironment = lib.mapAttrs (_: key: config.sops.secrets."flox/${key}".path) backendKeys // {
              DATABASE_URL = config.sops.secrets."flox/database-url".path;
            };
            dependsOn = dependencies;
            environment = {
              PORT = apiPort;
              BACKEND_STARTUP_SEED_MODE = "off";
              STATE_DB_FALLBACK_TO_MEMORY = "0";
              ML_URL = ml;
              BACKEND_PUBLIC_URL = "https://${api}";
            };
            healthUrl = "http://127.0.0.1:${apiPort}/health";
          };
          geisha.apps.flox-ml = {
            package = packages.ml;
            executable = "ml";
            environment.PORT = mlPort;
            healthUrl = "http://127.0.0.1:${mlPort}/health";
          };
          geisha.sites = {
            ${api} = {
              visibility = lib.mkDefault "public";
              extraConfig = "reverse_proxy 127.0.0.1:${apiPort}";
            };
            "ml.flox.danielkumlin.com" = {
              visibility = lib.mkDefault "public";
              extraConfig = "reverse_proxy 127.0.0.1:${mlPort}";
            };
            "flox.danielkumlin.com" = {
              visibility = lib.mkDefault "public";
              extraConfig = config.geisha.caddy.spa packages.webapp;
            };
          };
        })
        (lib.mkIf cfg.worker.enable {
          geisha.apps.flox-worker = {
            package = packages.worker;
            executable = "worker";
            secretEnvironment = {
              DATABASE_URL = config.sops.secrets."flox/database-url".path;
              REDIS_URL = config.sops.secrets."flox/redis-url".path;
            };
            dependsOn = dependencies;
            environment = {
              ML_URL = ml;
              STATE_DB_FALLBACK_TO_MEMORY = "0";
            };
          };
        })
        # Neither old replica was running. Do not start a scheduler or inject telemetry as part of the backend cutover.
        (lib.mkIf cfg.classifier.enable {
          geisha.apps.flox-classifier = {
            package = packages.classifier;
            executable = "classifier";
            secretEnvironment.REDIS_URL = config.sops.secrets."flox/redis-url".path;
            persistent = true;
            dependsOn = [ "redis-flox.service" ];
          };
        })
        (lib.mkIf cfg.simulator.enable {
          geisha.apps.flox-simulator = {
            package = packages.simulator;
            executable = "simulator";
            dependsOn = [ "geisha-flox-backend.service" ];
            environment.SIM_BACKEND_URL = "http://127.0.0.1:${apiPort}";
          };
        })
      ];
    };
}
