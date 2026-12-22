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
      rt = import ../_apps/runtime.nix { inherit lib pkgs; };
      stores = import ../_apps/stores.nix { inherit lib pkgs; };
      packages = inputs.flox.packages.x86_64-linux;
      api = "api.flox.danielkumlin.com";
      apiPort = "13104";
      mlPort = "13105";
      ml = "http://127.0.0.1:${mlPort}";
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
        (lib.mkIf (cfg.enable || cfg.postgres.enable) (stores.postgres "flox" pkgs.postgresql_15 13203))
        (lib.mkIf (cfg.enable || cfg.redis.enable) (stores.redis "flox" 13206 cfg.redis.appendOnly))
        {
          assertions = [
            {
              assertion = (cfg.classifier.enable || cfg.simulator.enable || cfg.worker.enable) -> cfg.enable;
              message = "Flox producers and consumers require the restored Flox backend.";
            }
          ];
        }
        (lib.mkIf cfg.enable {
          systemd.services.geisha-flox-backend = lib.mkMerge [
            (rt.service "flox-backend" "${packages.backend}/bin/backend")
            (rt.envFile "flox-backend")
            (rt.depends dependencies)
            {
              environment = {
                PORT = apiPort;
                BACKEND_STARTUP_SEED_MODE = "off";
                STATE_DB_FALLBACK_TO_MEMORY = "0";
                ML_URL = ml;
                BACKEND_PUBLIC_URL = "https://${api}";
              };
            }
          ];
          systemd.services.geisha-flox-ml = lib.mkMerge [
            (rt.service "flox-ml" "${packages.ml}/bin/ml")
            { environment.PORT = mlPort; }
          ];
          server.monitoring = {
            units = [
              "geisha-flox-backend.service"
              "geisha-flox-ml.service"
            ];
            http.flox-backend = "http://127.0.0.1:${apiPort}/health";
            http.flox-ml = "http://127.0.0.1:${mlPort}/health";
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
              extraConfig = rt.spa packages.webapp;
            };
          };
        })
        (lib.mkIf cfg.worker.enable {
          server.monitoring.units = [ "geisha-flox-worker.service" ];
          systemd.services.geisha-flox-worker = lib.mkMerge [
            (rt.service "flox-worker" "${packages.worker}/bin/worker")
            (rt.envFile "flox-worker")
            (rt.depends dependencies)
            { environment.ML_URL = ml; }
          ];
        })
        # Neither old replica was running. Do not start a scheduler or inject telemetry as part of the backend cutover.
        (lib.mkIf cfg.classifier.enable (rt.persistent "flox-classifier"))
        (lib.mkIf cfg.classifier.enable {
          server.monitoring.units = [ "geisha-flox-classifier.service" ];
          systemd.services.geisha-flox-classifier = lib.mkMerge [
            (rt.service "flox-classifier" "${packages.classifier}/bin/classifier")
            (rt.envFile "flox-classifier")
            (rt.depends [ "redis-flox.service" ])
          ];
        })
        (lib.mkIf cfg.simulator.enable {
          server.monitoring.units = [ "geisha-flox-simulator.service" ];
          systemd.services.geisha-flox-simulator = lib.mkMerge [
            (rt.service "flox-simulator" "${packages.simulator}/bin/simulator")
            (rt.depends [ "geisha-flox-backend.service" ])
            { environment.SIM_BACKEND_URL = "http://127.0.0.1:${apiPort}"; }
          ];
        })
      ];
    };
}
