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
      cfg = config.geisha.oncall;
      rt = import ../_apps/runtime.nix { inherit lib pkgs; };
      packages = inputs.oncall.packages.x86_64-linux;
      host = "oncall.danielkumlin.com";
      port = "13112";
    in
    {
      options.geisha.oncall = {
        enable = lib.mkEnableOption "oncall on Geisha";

      };
      config = lib.mkIf cfg.enable {
        systemd.services.geisha-oncall-server = lib.mkMerge [
          (rt.service "oncall-server" "${packages.server}/bin/server")
          (rt.envFile "oncall-server")
          {
            environment = {
              PORT = port;
              PUBLIC_ORIGIN = "https://${host}";
            };
          }
        ];
        server.monitoring = {
          units = [ "geisha-oncall-server.service" ];
          http.oncall-server = "http://127.0.0.1:${port}/health";
        };
        geisha.sites.${host} = {
          visibility = lib.mkDefault "public";
          extraConfig = ''
            handle_path /api/* {
              reverse_proxy 127.0.0.1:${port}
            }
            handle {
              ${rt.spa packages.client}
            }
          '';
        };
      };
    };
}
