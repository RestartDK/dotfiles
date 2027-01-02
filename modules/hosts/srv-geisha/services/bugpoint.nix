{ inputs, ... }:
{
  flake.modules.nixos.srv-geisha =
    { config, lib, ... }:
    let
      cfg = config.geisha.bugpoint;
      inherit (config.geisha) caddy;
      packages = inputs.bugpoint.packages.x86_64-linux;
      port = "13109";
      host = "bugpoint.danielkumlin.com";
      auth = caddy.forwardAuth cfg.authPort;
    in
    {
      options.geisha.bugpoint = {
        enable = lib.mkEnableOption "bugpoint on Geisha";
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
            message = "Bugpoint requires operator authentication on both origins.";
          }
        ];
        server.apps.bugpoint-mcp = {
          package = packages.mcp;
          executable = "mcp";
          persistent = true;
          wasi = true;
          environment = {
            PORT = port;
            BUGPOINT_UI_URL = "https://${host}";
          };
          healthUrl = "http://127.0.0.1:${port}/health";
        };
        geisha.sites = lib.mkIf (cfg.authPort != null) {
          ${host} = {
            visibility = lib.mkDefault "public";
            extraConfig = auth + caddy.spa packages.client;
          };
          "api.bugpoint.danielkumlin.com" = {
            visibility = lib.mkDefault "public";
            extraConfig = auth + "reverse_proxy 127.0.0.1:${port}";
          };
        };
      };
    };
}
