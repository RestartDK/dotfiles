{ config, ... }:
let
  inherit (config.flake.modules) nixos;
in
{
  flake.modules.nixos.srv-geisha =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.geisha.capstone;
      app = config.services.capstone;
      secretKeys = {
        DATABASE_URL = "database-url";
        EXPORT_SECRET = "export-secret";
        GOOGLE_GENERATIVE_AI_API_KEY = "google-generative-ai-api-key";
      };
    in
    {
      imports = [ nixos.capstone ];
      options.geisha.capstone = {
        enable = lib.mkEnableOption "capstone on Geisha";
        postgres.enable = lib.mkEnableOption "the restored PostgreSQL cluster without application writers";
      };
      config = lib.mkMerge [
        {
          services.capstone.enable = cfg.enable;
          geisha.postgres.capstone = lib.mkIf (cfg.enable || cfg.postgres.enable) {
            package = pkgs.postgresql_18;
            port = 13201;
          };
        }
        (lib.mkIf cfg.enable {
          sops.secrets = lib.mapAttrs' (
            _: key:
            lib.nameValuePair "capstone/${key}" {
              inherit key;
              sopsFile = ./capstone.yaml;
              restartUnits = [ "geisha-capstone.service" ];
            }
          ) secretKeys;
          services.capstone = {
            port = lib.mkDefault 13101;
            secretFiles = lib.mapAttrs (_: key: config.sops.secrets."capstone/${key}".path) secretKeys;
          };
          server.apps.capstone.dependsOn = [ "geisha-capstone-postgres.service" ];
          geisha.sites."capstone.danielkumlin.com" = {
            visibility = lib.mkDefault "public";
            extraConfig = "reverse_proxy 127.0.0.1:${toString app.port}";
          };
        })
      ];
    };
}
