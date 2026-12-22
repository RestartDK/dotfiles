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
      rt = import ../_apps/runtime.nix { inherit lib pkgs; };
      stores = import ../_apps/stores.nix { inherit lib pkgs; };
      data = import ../_apps/data.nix;
      port = 13114;
    in
    {
      options.geisha.umami = {
        enable = lib.mkEnableOption "umami on Geisha";
        postgres.enable = lib.mkEnableOption "the restored PostgreSQL cluster without application writers";
        twoFactor = lib.mkEnableOption "the original Umami two-factor encryption credential";
      };
      config = lib.mkMerge [
        (lib.mkIf (cfg.enable || cfg.postgres.enable) (stores.postgres "umami" pkgs.postgresql_15 13207))
        (lib.mkIf cfg.enable {
          services.umami = {
            enable = true;
            createPostgresqlDatabase = false;
            settings = {
              PORT = port;
              HOSTNAME = "127.0.0.1";
              APP_SECRET_FILE = "${data.runtime}/umami-app-secret";
              DATABASE_URL_FILE = "${data.runtime}/umami-database-url";
              TWO_FACTOR_ENCRYPTION_KEY_FILE = lib.mkIf cfg.twoFactor "${data.runtime}/umami-two-factor";
            };
          };
          systemd.services.umami = lib.mkMerge [
            data.secrets
            (rt.depends [ "geisha-umami-postgres.service" ])
            { serviceConfig.RestrictAddressFamilies = [ "AF_UNIX" ]; }
          ];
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
