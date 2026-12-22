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
      rt = import ../_apps/runtime.nix { inherit lib pkgs; };
      stores = import ../_apps/stores.nix { inherit lib pkgs; };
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
        (lib.mkIf (cfg.enable || cfg.postgres.enable) (stores.postgres "holodeck" pkgs.postgresql_15 13202))
        (lib.mkIf (cfg.enable || cfg.redis.enable) (stores.redis "holodeck" 13205 cfg.redis.appendOnly))
        (lib.mkIf cfg.enable {
          systemd.services.geisha-holodeck-backend = lib.mkMerge [
            (rt.service "holodeck-backend" "${packages.backend}/bin/backend")
            (rt.envFile "holodeck-backend")
            (rt.depends [
              "geisha-holodeck-postgres.service"
              "redis-holodeck.service"
            ])
            {
              environment = {
                PORT = apiPort;
                SESSION_COOKIE_SECURE = "true";
                WEBAPP_ORIGIN = "https://${web}";
                BACKEND_PUBLIC_URL = "https://${api}";
                OTEL_SDK_DISABLED = "true";
              };
            }
          ];
          systemd.services.geisha-holodeck-webapp = lib.mkMerge [
            (rt.service "holodeck-webapp" "${packages.webapp}/bin/webapp")
            {
              environment = {
                PORT = webPort;
                BACKEND_PROXY_TARGET = "http://127.0.0.1:${apiPort}";
              };
            }
          ];
          server.monitoring = {
            units = [
              "geisha-holodeck-backend.service"
              "geisha-holodeck-webapp.service"
            ];
            http.holodeck-backend = "http://127.0.0.1:${apiPort}/health";
            http.holodeck-webapp = "http://127.0.0.1:${webPort}/api/health";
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
