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
      cfg = config.geisha.sparkyfitness;
      app = config.services.sparkyfitness;
      packages = inputs.sparkyfitness.packages.x86_64-linux;
      rt = import ../_apps/runtime.nix { inherit lib pkgs; };
      stores = import ../_apps/stores.nix { inherit lib pkgs; };
      data = import ../_apps/data.nix;
      files = "${data.root}/sparkyfitness";
      host = "sparkyfitness.danielkumlin.com";
      postgres = pkgs.postgresql_18;
      port = 13208;
    in
    {
      imports = [ inputs.sparkyfitness.nixosModules.default ];
      options.geisha.sparkyfitness = {
        enable = lib.mkEnableOption "SparkyFitness on Geisha";
        postgres.enable = lib.mkEnableOption "the restored PostgreSQL cluster without application writers";
      };
      config = lib.mkMerge [
        (lib.mkIf (cfg.enable || cfg.postgres.enable) (stores.postgres "sparkyfitness" postgres port))
        (lib.mkIf cfg.enable {
          services.sparkyfitness = {
            enable = true;
            nginx.enable = false;
            frontendPackage = packages.sparkyfitness-frontend;
            # Match pg_dump to the restored cluster. Upstream exposes only a port,
            # not a bind address; keep the API behind Caddy even on the tailnet.
            backendPackage =
              (packages.sparkyfitness-server.override { postgresql = postgres; }).overrideAttrs
                (old: {
                  postPatch = (old.postPatch or "") + ''
                    substituteInPlace SparkyFitnessServer/SparkyFitnessServer.ts \
                      --replace-fail 'app.listen(PORT)' "app.listen(Number(PORT), '127.0.0.1')"
                  '';
                });
            frontendUrl = "https://${host}";
            port = 13115;
            environmentFile = "${data.runtime}/sparkyfitness-server.env";
            database = {
              createLocally = false;
              host = "/run/geisha-sparkyfitness-postgres";
              inherit port;
            };
            # Upstream creates its state directory at boot. Never let tmpfiles
            # create empty recovery paths on the root disk before the mount.
            stateDir = "/run/sparkyfitness";
          };
          systemd.services.sparkyfitness = lib.mkMerge [
            (data.restored "sparkyfitness-server")
            data.secrets
            (rt.depends [ "geisha-sparkyfitness-postgres.service" ])
            {
              unitConfig.AssertPathIsDirectory = [
                "${files}/uploads"
                "${files}/backups"
              ];
              serviceConfig = {
                RuntimeDirectory = "sparkyfitness";
                BindPaths = [
                  "${files}/uploads:${app.stateDir}/uploads"
                  "${files}/backups:${app.stateDir}/backup"
                ];
                UMask = "0077";
              };
            }
          ];
          geisha.backup.files = [
            "sparkyfitness"
            "uploads"
          ];
          server.monitoring = {
            units = [ "sparkyfitness.service" ];
            http.sparkyfitness = "http://127.0.0.1:${toString app.port}/api/health";
          };
          geisha.sites.${host} = {
            visibility = lib.mkDefault "public";
            logFormat = null;
            extraConfig = ''
              request_body {
                max_size 10MiB
              }
              @health path /health-data /health-data/*
              rewrite @health /api{uri}
              @backend path /api /api/* /uploads /uploads/* /mcp /mcp/* /.well-known/oauth-* /.well-known/openid-configuration
              handle @backend {
                reverse_proxy 127.0.0.1:${toString app.port}
              }
              handle /assets/* {
                root * ${app.frontendPackage}
                header Cache-Control "public, max-age=31536000, immutable"
                file_server
              }
              handle {
                header Cache-Control "no-cache, no-store, must-revalidate"
                ${rt.spa app.frontendPackage}
              }
            '';
          };
        })
      ];
    };
}
