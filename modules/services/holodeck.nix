{ config, inputs, ... }:
let
  inherit (config.flake.modules) nixos;
in
{
  flake.modules.nixos.holodeck =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      inherit (lib) mkOption types;
      cfg = config.services.holodeck;
      packages = inputs.holodeck.packages.${pkgs.stdenv.hostPlatform.system};
      origin = types.strMatching "https?://[[:alnum:].-]+(:[0-9]+)?";
      backend = "http://127.0.0.1:${toString cfg.port}";
    in
    {
      imports = [ nixos.native-apps ];
      options.services.holodeck = {
        enable = lib.mkEnableOption "Holodeck";
        port = mkOption { type = types.port; };
        webPort = mkOption { type = types.port; };
        publicOrigin = mkOption { type = origin; };
        webappOrigin = mkOption { type = origin; };
        secureCookies = mkOption {
          type = types.bool;
          default = true;
        };
        telemetry = lib.mkEnableOption "Holodeck OpenTelemetry";
        secretFiles = lib.genAttrs [
          "DATABASE_URL"
          "REDIS_URL"
          "APP_SECRET_KEY"
          "GOOGLE_CLIENT_ID"
          "GOOGLE_CLIENT_SECRET"
          "OPENAI_API_KEY"
          "ELEVENLABS_API_KEY"
        ] (_: mkOption { type = types.strMatching "/[^[:space:]:]+"; });
      };
      config = lib.mkIf cfg.enable {
        assertions = [
          {
            assertion = cfg.port != cfg.webPort;
            message = "Holodeck API and webapp need distinct ports.";
          }
        ];
        server.apps.holodeck-backend = {
          package = packages.backend;
          executable = "backend";
          secretEnvironment = cfg.secretFiles;
          environment = {
            PORT = toString cfg.port;
            CACHE_USE_REDIS = "true";
            SESSION_COOKIE_SECURE = lib.boolToString cfg.secureCookies;
            WEBAPP_ORIGIN = cfg.webappOrigin;
            BACKEND_PUBLIC_URL = cfg.publicOrigin;
            OTEL_SDK_DISABLED = lib.boolToString (!cfg.telemetry);
          };
          healthUrl = "${backend}/health";
        };
        server.apps.holodeck-webapp = {
          package = packages.webapp;
          executable = "webapp";
          environment = {
            PORT = toString cfg.webPort;
            BACKEND_PROXY_TARGET = backend;
          };
          healthUrl = "http://127.0.0.1:${toString cfg.webPort}/api/health";
        };
      };
    };
}
