{ inputs, ... }:
{
  flake.modules.nixos.srv-geisha =
    { config, lib, ... }:
    let
      cfg = config.geisha.oncall;
      packages = inputs.oncall.packages.x86_64-linux;
      host = "oncall.danielkumlin.com";
      port = "13112";
    in
    {
      options.geisha.oncall = {
        enable = lib.mkEnableOption "oncall on Geisha";
      };
      config = lib.mkIf cfg.enable {
        geisha.apps.oncall-server = {
          package = packages.server;
          executable = "server";
          envFile = true;
          environment = {
            PORT = port;
            PUBLIC_ORIGIN = "https://${host}";
          };
          healthUrl = "http://127.0.0.1:${port}/health";
        };
        geisha.sites.${host} = {
          visibility = lib.mkDefault "public";
          extraConfig = ''
            handle_path /api/* {
              reverse_proxy 127.0.0.1:${port}
            }
            handle {
              ${config.geisha.caddy.spa packages.client}
            }
          '';
        };
      };
    };
}
