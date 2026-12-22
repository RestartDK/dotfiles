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
      cfg = config.geisha.capstone;
      rt = import ../_apps/runtime.nix { inherit lib pkgs; };
      stores = import ../_apps/stores.nix { inherit lib pkgs; };
      package = inputs.capstone.packages.x86_64-linux.default;
      port = "13101";
    in
    {
      options.geisha.capstone = {
        enable = lib.mkEnableOption "capstone on Geisha";
        postgres.enable = lib.mkEnableOption "the restored PostgreSQL cluster without application writers";
      };
      config = lib.mkMerge [
        (lib.mkIf (cfg.enable || cfg.postgres.enable) (stores.postgres "capstone" pkgs.postgresql_18 13201))
        (lib.mkIf cfg.enable {
          systemd.services.geisha-capstone = lib.mkMerge [
            (rt.service "capstone" "${package}/bin/capstone")
            (rt.envFile "capstone")
            (rt.depends [ "geisha-capstone-postgres.service" ])
            { environment.PORT = port; }
          ];
          server.monitoring = {
            units = [ "geisha-capstone.service" ];
            http.capstone = "http://127.0.0.1:${port}/";
          };
          geisha.sites."capstone.danielkumlin.com" = {
            visibility = lib.mkDefault "public";
            extraConfig = "reverse_proxy 127.0.0.1:${port}";
          };
        })
      ];
    };
}
