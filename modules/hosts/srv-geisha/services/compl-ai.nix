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
      cfg = config.geisha.complai;
      rt = import ../_apps/runtime.nix { inherit lib pkgs; };
      package = inputs.complai.packages.x86_64-linux.default;
      port = "13110";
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
      config = lib.mkIf cfg.enable (
        lib.mkMerge [
          (rt.persistent "complai")
          {
            assertions = [
              {
                assertion = cfg.authPort != null;
                message = "Compl.ai requires operator authentication.";
              }
            ];
            systemd.services.geisha-complai = lib.mkMerge [
              (rt.service "complai" (rt.restricted package "compl.ai"))
              rt.sandbox
              (rt.envFile "complai")
              { environment.PORT = port; }
            ];
            server.monitoring = {
              units = [ "geisha-complai.service" ];
              http.complai = "http://127.0.0.1:${port}/api/health";
            };
            geisha.sites."complai.danielkumlin.com" = lib.mkIf (cfg.authPort != null) {
              visibility = lib.mkDefault "public";
              extraConfig = rt.forwardAuth cfg.authPort + "reverse_proxy 127.0.0.1:${port}";
            };
          }
        ]
      );
    };
}
