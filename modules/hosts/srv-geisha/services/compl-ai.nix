{ inputs, ... }:
{
  flake.modules.nixos.srv-geisha =
    { config, lib, ... }:
    let
      cfg = config.geisha.complai;
      port = "13110";
      secretKeys = {
        ANTHROPIC_API_KEY = "anthropic-api-key";
        DAYTONA_API_KEY = "daytona-api-key";
      };
    in
    {
      options.geisha.complai = {
        enable = lib.mkEnableOption "compl-ai on Geisha";
        authPort = lib.mkOption {
          type = lib.types.nullOr lib.types.port;
          default = null;
          description = "Loopback operator-only forward-auth endpoint implementing /verify. Required before enabling this service.";
        };
      };
      config = lib.mkIf cfg.enable {
        assertions = [
          {
            assertion = cfg.authPort != null;
            message = "Compl.ai requires operator authentication.";
          }
        ];
        sops.secrets = lib.mapAttrs' (
          _: key:
          lib.nameValuePair "complai/${key}" {
            inherit key;
            sopsFile = ./compl-ai.yaml;
            restartUnits = [ "geisha-complai.service" ];
          }
        ) secretKeys;
        server.apps.complai = {
          package = inputs.complai.packages.x86_64-linux.default;
          executable = "compl.ai";
          persistent = true;
          wasi = true;
          secretEnvironment = lib.mapAttrs (_: key: config.sops.secrets."complai/${key}".path) secretKeys;
          environment.PORT = port;
          healthUrl = "http://127.0.0.1:${port}/api/health";
        };
        geisha.sites."complai.danielkumlin.com" = lib.mkIf (cfg.authPort != null) {
          visibility = lib.mkDefault "public";
          extraConfig = config.geisha.caddy.forwardAuth cfg.authPort + "reverse_proxy 127.0.0.1:${port}";
        };
      };
    };
}
