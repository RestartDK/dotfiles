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
      port = "13101";
    in
    {
      options.geisha.capstone = {
        enable = lib.mkEnableOption "capstone on Geisha";
        postgres.enable = lib.mkEnableOption "the restored PostgreSQL cluster without application writers";
      };
      config = lib.mkMerge [
        {
          geisha.postgres.capstone = lib.mkIf (cfg.enable || cfg.postgres.enable) {
            package = pkgs.postgresql_18;
            port = 13201;
          };
        }
        (lib.mkIf cfg.enable {
          geisha.apps.capstone = {
            package = inputs.capstone.packages.x86_64-linux.default;
            envFile = true;
            dependsOn = [ "geisha-capstone-postgres.service" ];
            environment.PORT = port;
            healthUrl = "http://127.0.0.1:${port}/";
          };
          geisha.sites."capstone.danielkumlin.com" = {
            visibility = lib.mkDefault "public";
            extraConfig = "reverse_proxy 127.0.0.1:${port}";
          };
        })
      ];
    };
}
