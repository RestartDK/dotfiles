{ config, inputs, ... }:
let
  inherit (config.flake.modules) nixos;
in
{
  flake.modules.nixos.dandori =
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
}
