{ config, inputs, ... }:
let
  inherit (config.flake.modules) nixos;
in
{
  flake.modules.nixos = {
    flox =
      {
        config,
        lib,
        pkgs,
        ...
      }:
      let
        inherit (lib) mkOption types;
        cfg = config.services.flox;
        packages = inputs.flox.packages.${pkgs.stdenv.hostPlatform.system};
        backend = "http://127.0.0.1:${toString cfg.port}";
        ml = "http://127.0.0.1:${toString cfg.mlPort}";
        backendKeys = [
          "OPENAI_API_KEY"
          "ESCALATION_PHONE_NUMBER"
          "ELEVENLABS_API_KEY"
          "ELEVENLABS_AGENT_ID"
          "ELEVENLABS_PHONE_NUMBER_ID"
          "ELEVENLABS_WEBHOOK_SECRET"
        ];
      in
      {
        imports = [ nixos.native-apps ];
        options.services.flox = {
          enable = lib.mkEnableOption "Flox";
          port = mkOption { type = types.port; };
          mlPort = mkOption { type = types.port; };
          publicOrigin = mkOption { type = types.strMatching "https?://[[:alnum:].-]+(:[0-9]+)?"; };
          worker.enable = lib.mkEnableOption "Flox queue worker";
          classifier.enable = lib.mkEnableOption "Flox beat scheduler";
          simulator.enable = lib.mkEnableOption "Flox telemetry simulator";
          secretFiles =
            lib.genAttrs [ "DATABASE_URL" "REDIS_URL" ] (
              _: mkOption { type = types.strMatching "/[^[:space:]:]+"; }
            )
            // lib.genAttrs backendKeys (
              _:
              mkOption {
                type = types.nullOr (types.strMatching "/[^[:space:]:]+");
                default = null;
              }
            );
        };
        config = lib.mkIf cfg.enable {
          assertions = [
            {
              assertion = cfg.port != cfg.mlPort;
              message = "Flox API and ML service need distinct ports.";
            }
          ];
          server.apps.flox-backend = {
            package = packages.backend;
            executable = "backend";
            secretEnvironment = lib.filterAttrs (_: path: path != null) (
              removeAttrs cfg.secretFiles [ "REDIS_URL" ]
            );
            environment = {
              PORT = toString cfg.port;
              BACKEND_STARTUP_SEED_MODE = "off";
              STATE_DB_FALLBACK_TO_MEMORY = "0";
              ML_URL = ml;
              BACKEND_PUBLIC_URL = cfg.publicOrigin;
            };
            healthUrl = "${backend}/health";
          };
          server.apps.flox-ml = {
            package = packages.ml;
            executable = "ml";
            environment.PORT = toString cfg.mlPort;
            healthUrl = "${ml}/health";
          };
          server.apps.flox-worker = lib.mkIf cfg.worker.enable {
            package = packages.worker;
            executable = "worker";
            secretEnvironment = { inherit (cfg.secretFiles) DATABASE_URL REDIS_URL; };
            environment = {
              ML_URL = ml;
              STATE_DB_FALLBACK_TO_MEMORY = "0";
            };
          };
          server.apps.flox-classifier = lib.mkIf cfg.classifier.enable {
            package = packages.classifier;
            executable = "classifier";
            secretEnvironment = { inherit (cfg.secretFiles) REDIS_URL; };
          };
          server.apps.flox-simulator = lib.mkIf cfg.simulator.enable {
            package = packages.simulator;
            executable = "simulator";
            environment.SIM_BACKEND_URL = backend;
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
        cfg = config.geisha.flox;
        packages = inputs.flox.packages.x86_64-linux;
        api = "api.flox.danielkumlin.com";
        app = config.services.flox;
        backendKeys =
          lib.optionalAttrs cfg.openai {
            OPENAI_API_KEY = "openai-api-key";
          }
          // lib.optionalAttrs cfg.voice {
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
        imports = [ nixos.flox ];
        options.geisha.flox = {
          enable = lib.mkEnableOption "flox on Geisha";
          openai = lib.mkEnableOption "the Flox OpenAI agent";
          voice = lib.mkEnableOption "Flox phone escalation through ElevenLabs";
          postgres.enable = lib.mkEnableOption "the restored PostgreSQL cluster without application writers";
          redis.enable = lib.mkEnableOption "the restored Redis instance without application writers";
          redis.appendOnly = lib.mkEnableOption "loading the restored multipart AOF instead of RDB alone";
          worker.enable = lib.mkEnableOption "the Flox queue consumer after draining the previous worker";
          classifier.enable = lib.mkEnableOption "the single restored Flox beat scheduler";
          simulator.enable = lib.mkEnableOption "Flox telemetry injection";
        };
        config = lib.mkMerge [
          {
            services.flox = {
              inherit (cfg) enable;
              worker.enable = cfg.worker.enable;
              classifier.enable = cfg.classifier.enable;
              simulator.enable = cfg.simulator.enable;
            };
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
            services.flox = {
              port = lib.mkDefault 13104;
              mlPort = lib.mkDefault 13105;
              publicOrigin = "https://${api}";
              secretFiles = lib.mapAttrs (_: key: config.sops.secrets."flox/${key}".path) backendKeys // {
                DATABASE_URL = config.sops.secrets."flox/database-url".path;
                REDIS_URL = lib.mkIf (
                  cfg.worker.enable || cfg.classifier.enable
                ) config.sops.secrets."flox/redis-url".path;
              };
            };
            server.apps.flox-backend.dependsOn = dependencies;
            geisha.sites = {
              ${api} = {
                visibility = lib.mkDefault "public";
                extraConfig = "reverse_proxy 127.0.0.1:${toString app.port}";
              };
              "ml.flox.danielkumlin.com" = {
                visibility = lib.mkDefault "public";
                extraConfig = "reverse_proxy 127.0.0.1:${toString app.mlPort}";
              };
              "flox.danielkumlin.com" = {
                visibility = lib.mkDefault "public";
                extraConfig = config.geisha.caddy.spa packages.webapp;
              };
            };
          })
          (lib.mkIf cfg.worker.enable {
            server.apps.flox-worker.dependsOn = dependencies;
          })
          (lib.mkIf cfg.classifier.enable {
            server.apps.flox-classifier = {
              persistent = true;
              dependsOn = [ "redis-flox.service" ];
            };
          })
          (lib.mkIf cfg.simulator.enable {
            server.apps.flox-simulator.dependsOn = [ "geisha-flox-backend.service" ];
          })
        ];
      };
  };
}
