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
      cfg = config.geisha.capstone;
      port = "13101";
      secretKeys = {
        DATABASE_URL = "database-url";
        EXPORT_SECRET = "export-secret";
        GOOGLE_GENERATIVE_AI_API_KEY = "google-generative-ai-api-key";
      };
    in
    {
      options.geisha.capstone = {
        enable = lib.mkEnableOption "capstone on Geisha";
        postgres.enable = lib.mkEnableOption "the restored PostgreSQL cluster without application writers";
      };
      config = lib.mkMerge [
        {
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
          geisha.apps.capstone = {
            package = inputs.capstone.packages.x86_64-linux.default;
            secretEnvironment = lib.mapAttrs (_: key: config.sops.secrets."capstone/${key}".path) secretKeys;
            dependsOn = [ "geisha-capstone-postgres.service" ];
            environment.PORT = port;
            healthUrl = "http://127.0.0.1:${port}/";
          };
          geisha.sites."capstone.danielkumlin.com" = {
            visibility = lib.mkDefault "public";
            extraConfig = "reverse_proxy 127.0.0.1:${port}";
          };
        })
      ];
    };
}
