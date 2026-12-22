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
      cfg = config.geisha.dandori;
      rt = import ../_apps/runtime.nix { inherit lib pkgs; };
      stores = import ../_apps/stores.nix { inherit lib pkgs; };
      packages = inputs.dandori.packages.x86_64-linux;
      port = "13106";
      api = "api.dandori.danielkumlin.com";
      web = "web.dandori.danielkumlin.com";
    in
    {
      options.geisha.dandori = {
        enable = lib.mkEnableOption "dandori on Geisha";
        postgres.enable = lib.mkEnableOption "the restored PostgreSQL cluster without application writers";
      };
      config = lib.mkMerge [
        (lib.mkIf (cfg.enable || cfg.postgres.enable) (stores.postgres "dandori" pkgs.postgresql_15 13204))
        (lib.mkIf cfg.enable {
          systemd.services.geisha-dandori-server = lib.mkMerge [
            (rt.service "dandori-server" "${packages.server}/bin/server")
            (rt.envFile "dandori-server")
            (rt.depends [ "geisha-dandori-postgres.service" ])
            {
              environment = {
                PORT = port;
                BETTER_AUTH_URL = "https://${api}";
                CORS_ORIGIN = "https://${web}";
              };
            }
          ];
          server.monitoring = {
            units = [ "geisha-dandori-server.service" ];
            http.dandori-server = "http://127.0.0.1:${port}/";
          };
          geisha.sites = {
            ${api} = {
              visibility = lib.mkDefault "public";
              extraConfig = "reverse_proxy 127.0.0.1:${port}";
            };
            ${web} = {
              visibility = lib.mkDefault "public";
              extraConfig = rt.spa packages.web;
            };
          };
        })
      ];
    };
}
