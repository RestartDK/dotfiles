{
  flake.modules.nixos.srv-geisha =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.geisha.umami;
      inherit (config.geisha) secretRoot;
      port = 13114;
    in
    {
      options.geisha.umami = {
        enable = lib.mkEnableOption "umami on Geisha";
        postgres.enable = lib.mkEnableOption "the restored PostgreSQL cluster without application writers";
        twoFactor = lib.mkEnableOption "the original Umami two-factor encryption credential";
      };
      config = lib.mkMerge [
        {
          geisha.postgres.umami = lib.mkIf (cfg.enable || cfg.postgres.enable) {
            package = pkgs.postgresql_15;
            port = 13207;
          };
        }
        (lib.mkIf cfg.enable {
          services.umami = {
            enable = true;
            createPostgresqlDatabase = false;
            settings = {
              PORT = port;
              HOSTNAME = "127.0.0.1";
              APP_SECRET_FILE = "${secretRoot}/umami-app-secret";
              DATABASE_URL_FILE = "${secretRoot}/umami-database-url";
              TWO_FACTOR_ENCRYPTION_KEY_FILE = lib.mkIf cfg.twoFactor "${secretRoot}/umami-two-factor";
            };
          };
          geisha.unitPolicy.umami = {
            secrets = true;
            dependsOn = [ "geisha-umami-postgres.service" ];
          };
          systemd.services.umami.serviceConfig.RestrictAddressFamilies = [ "AF_UNIX" ];
          geisha.backup.files = [ "umami" ];
          server.monitoring = {
            units = [ "umami.service" ];
            http.umami = "http://127.0.0.1:${toString port}/api/heartbeat";
          };
          geisha.sites."umami.danielkumlin.com" = {
            visibility = lib.mkDefault "public";
            extraConfig = "reverse_proxy 127.0.0.1:${toString port}";
          };
        })
      ];
    };
}
