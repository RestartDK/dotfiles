{ config, inputs, ... }:
let
  inherit (config.flake.modules) nixos;
in
{
  flake.modules.nixos = {
    capstone =
      {
        config,
        lib,
        pkgs,
        ...
      }:
      let
        inherit (lib) mkOption types;
        cfg = config.services.capstone;
      in
      {
        imports = [ nixos.native-apps ];
        options.services.capstone = {
          enable = lib.mkEnableOption "Capstone";
          port = mkOption { type = types.port; };
          secretFiles =
            lib.genAttrs [ "DATABASE_URL" "GOOGLE_GENERATIVE_AI_API_KEY" ] (
              _: mkOption { type = types.strMatching "/[^[:space:]:]+"; }
            )
            // {
              EXPORT_SECRET = mkOption {
                type = types.nullOr (types.strMatching "/[^[:space:]:]+");
                default = null;
              };
            };
        };
        config.server.apps.capstone = lib.mkIf cfg.enable {
          package = inputs.capstone.packages.${pkgs.stdenv.hostPlatform.system}.default;
          environment.PORT = toString cfg.port;
          secretEnvironment = lib.filterAttrs (_: path: path != null) cfg.secretFiles;
          healthUrl = "http://127.0.0.1:${toString cfg.port}/";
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
        cfg = config.geisha.capstone;
        app = config.services.capstone;
        secretKeys = {
          DATABASE_URL = "database-url";
          GOOGLE_GENERATIVE_AI_API_KEY = "google-generative-ai-api-key";
        }
        // lib.optionalAttrs cfg.exports {
          EXPORT_SECRET = "export-secret";
        };
      in
      {
        imports = [ nixos.capstone ];
        options.geisha.capstone = {
          enable = lib.mkEnableOption "capstone on Geisha";
          exports = lib.mkEnableOption "authenticated Capstone study exports";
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
  };
}
