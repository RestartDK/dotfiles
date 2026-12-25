{ config, inputs, ... }:
let
  inherit (config.flake.modules) nixos;
in
{
  flake.modules.nixos.capstone =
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
        secretFiles = lib.genAttrs [ "DATABASE_URL" "EXPORT_SECRET" "GOOGLE_GENERATIVE_AI_API_KEY" ] (
          _: mkOption { type = types.strMatching "/[^[:space:]:]+"; }
        );
      };
      config.server.apps.capstone = lib.mkIf cfg.enable {
        package = inputs.capstone.packages.${pkgs.stdenv.hostPlatform.system}.default;
        environment.PORT = toString cfg.port;
        secretEnvironment = cfg.secretFiles;
        healthUrl = "http://127.0.0.1:${toString cfg.port}/";
      };
    };
}
