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
      cfg = config.geisha.bugpoint;
      rt = import ../_apps/runtime.nix { inherit lib pkgs; };
      packages = inputs.bugpoint.packages.x86_64-linux;
      port = "13109";
      host = "bugpoint.danielkumlin.com";
      auth = rt.forwardAuth cfg.authPort;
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
      config = lib.mkIf cfg.enable (
        lib.mkMerge [
          (rt.persistent "bugpoint-mcp")
          {
            assertions = [
              {
                assertion = cfg.authPort != null;
                message = "Bugpoint requires operator authentication on both origins.";
              }
            ];
            systemd.services.geisha-bugpoint-mcp = lib.mkMerge [
              (rt.service "bugpoint-mcp" (rt.restricted packages.mcp "mcp"))
              rt.sandbox
              {
                environment = {
                  PORT = port;
                  BUGPOINT_UI_URL = "https://${host}";
                };
              }
            ];
            services.caddy.virtualHosts = lib.mkIf (cfg.authPort != null) {
              ${host}.extraConfig = auth + rt.spa packages.client;
              "api.bugpoint.danielkumlin.com".extraConfig = auth + "reverse_proxy 127.0.0.1:${port}";
            };
          }
        ]
      );
    };
}
