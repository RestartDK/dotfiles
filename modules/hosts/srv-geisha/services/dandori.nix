{ config, inputs, ... }:
let
  inherit (config.flake.modules) nixos;
in
{
  flake.modules.nixos = {
    dandori =
      {
        config,
        lib,
        pkgs,
        ...
      }:
      let
        inherit (lib) mkOption types;
        cfg = config.services.dandori;
        origin = types.strMatching "https?://[[:alnum:].-]+(:[0-9]+)?";
      in
      {
        imports = [ nixos.native-apps ];
        options.services.dandori = {
          enable = lib.mkEnableOption "Dandori";
          port = mkOption { type = types.port; };
          authOrigin = mkOption { type = origin; };
          webappOrigin = mkOption { type = origin; };
          secretFiles = lib.genAttrs [
            "DATABASE_URL"
            "BETTER_AUTH_SECRET"
            "GOOGLE_CLIENT_ID"
            "GOOGLE_CLIENT_SECRET"
            "GOOGLE_GENERATIVE_AI_API_KEY"
          ] (_: mkOption { type = types.strMatching "/[^[:space:]:]+"; });
        };
        config.server.apps.dandori-server = lib.mkIf cfg.enable {
          package = inputs.dandori.packages.${pkgs.stdenv.hostPlatform.system}.server;
          executable = "server";
          environment = {
            PORT = toString cfg.port;
            BETTER_AUTH_URL = cfg.authOrigin;
            CORS_ORIGIN = cfg.webappOrigin;
          };
          secretEnvironment = cfg.secretFiles;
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
        cfg = config.geisha.dandori;
        packages = inputs.dandori.packages.x86_64-linux;
        app = config.services.dandori;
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
        imports = [ nixos.dandori ];
        options.geisha.dandori = {
          enable = lib.mkEnableOption "dandori on Geisha";
          postgres.enable = lib.mkEnableOption "the restored PostgreSQL cluster without application writers";
        };
        config = lib.mkMerge [
          {
            services.dandori.enable = cfg.enable;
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
            services.dandori = {
              port = lib.mkDefault 13106;
              authOrigin = "https://${api}";
              webappOrigin = "https://${web}";
              secretFiles = lib.mapAttrs (_: key: config.sops.secrets."dandori/${key}".path) secretKeys;
            };
            server.apps.dandori-server.dependsOn = [ "geisha-dandori-postgres.service" ];
            geisha.sites = {
              ${api} = {
                visibility = lib.mkDefault "public";
                extraConfig = "reverse_proxy 127.0.0.1:${toString app.port}";
              };
              ${web} = {
                visibility = lib.mkDefault "public";
                extraConfig = config.geisha.caddy.spa packages.web;
              };
            };
          })
        ];
      };
  };
}
