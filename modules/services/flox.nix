{ config, inputs, ... }:
let
  inherit (config.flake.modules) nixos;
in
{
  flake.modules.nixos.flox =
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
        "DATABASE_URL"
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
        secretFiles = lib.genAttrs (backendKeys ++ [ "REDIS_URL" ]) (
          _: mkOption { type = types.strMatching "/[^[:space:]:]+"; }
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
          secretEnvironment = lib.genAttrs backendKeys (key: cfg.secretFiles.${key});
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
}
