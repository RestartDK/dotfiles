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
      cfg = config.geisha.dandori;
      packages = inputs.dandori.packages.x86_64-linux;
      port = "13106";
      api = "api.dandori.danielkumlin.com";
      web = "web.dandori.danielkumlin.com";
      secretKeys = {
        DATABASE_URL = "database-url";
        BETTER_AUTH_SECRET = "better-auth-secret";
        GOOGLE_CLIENT_ID = "google-client-id";
        GOOGLE_CLIENT_SECRET = "google-client-secret";
        GOOGLE_GENERATIVE_AI_API_KEY = "google-generative-ai-api-key";
      };
    in
    {
      options.geisha.dandori = {
        enable = lib.mkEnableOption "dandori on Geisha";
        postgres.enable = lib.mkEnableOption "the restored PostgreSQL cluster without application writers";
      };
      config = lib.mkMerge [
        {
          geisha.postgres.dandori = lib.mkIf (cfg.enable || cfg.postgres.enable) {
            package = pkgs.postgresql_15;
            port = 13204;
          };
        }
        (lib.mkIf cfg.enable {
          sops.secrets = lib.mapAttrs' (
            _: key:
            lib.nameValuePair "dandori/${key}" {
              inherit key;
              sopsFile = ./dandori.yaml;
              restartUnits = [ "geisha-dandori-server.service" ];
            }
          ) secretKeys;
          geisha.apps.dandori-server = {
            package = packages.server;
            executable = "server";
            secretEnvironment = lib.mapAttrs (_: key: config.sops.secrets."dandori/${key}".path) secretKeys;
            dependsOn = [ "geisha-dandori-postgres.service" ];
            environment = {
              PORT = port;
              BETTER_AUTH_URL = "https://${api}";
              CORS_ORIGIN = "https://${web}";
            };
            healthUrl = "http://127.0.0.1:${port}/";
          };
          geisha.sites = {
            ${api} = {
              visibility = lib.mkDefault "public";
              extraConfig = "reverse_proxy 127.0.0.1:${port}";
            };
            ${web} = {
              visibility = lib.mkDefault "public";
              extraConfig = config.geisha.caddy.spa packages.web;
            };
          };
        })
      ];
    };
}
