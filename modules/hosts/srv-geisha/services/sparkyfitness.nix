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
      rt = import ../_apps/runtime.nix { inherit lib pkgs; };
      stores = import ../_apps/stores.nix { inherit lib pkgs; };
      data = import ../_apps/data.nix;
      network = "geisha-sparkyfitness";
      files = "${data.root}/sparkyfitness";
      host = "sparkyfitness.danielkumlin.com";
      port = 13208;
    in
    {
      options.geisha.sparkyfitness = {
        enable = lib.mkEnableOption "sparkyfitness on Geisha";
        postgres.enable = lib.mkEnableOption "the restored PostgreSQL cluster without application writers";
      };
      config = lib.mkMerge [
        (lib.mkIf (cfg.enable || cfg.postgres.enable) (
          stores.postgres "sparkyfitness" pkgs.postgresql_18 port
        ))
        (lib.mkIf cfg.enable {
          virtualisation.podman.enable = true;
          virtualisation.oci-containers = {
            backend = "podman";
            containers.geisha-sparkyfitness-server = {
              image = "docker.io/codewithcj/sparkyfitness_server@sha256:453a64787dc75f72e86c271748e37813985d85d53e194f53710a98ca667fa5b4";
              networks = [ network ];
              environmentFiles = [ "${data.runtime}/sparkyfitness-server.env" ];
              environment = {
                # node-postgres treats an absolute host as a Unix socket directory.
                SPARKY_FITNESS_DB_HOST = "/run/postgresql";
                SPARKY_FITNESS_DB_PORT = toString port;
                SPARKY_FITNESS_FRONTEND_URL = "https://${host}";
              };
              volumes = [
                "/run/geisha-sparkyfitness-postgres:/run/postgresql:ro"
                "${files}/uploads:/app/SparkyFitnessServer/uploads"
                "${files}/backups:/app/SparkyFitnessServer/backup"
              ];
              extraOptions = [ "--stop-timeout=20" ];
            };
            containers.geisha-sparkyfitness-frontend = {
              image = "docker.io/codewithcj/sparkyfitness@sha256:36efa14cf528ce4e05b388cd144a93c7ca978f64a8e16efc9c744e94784e6542";
              networks = [ network ];
              environment = {
                SPARKY_FITNESS_FRONTEND_URL = "https://${host}";
                SPARKY_FITNESS_SERVER_HOST = "geisha-sparkyfitness-server";
                SPARKY_FITNESS_SERVER_PORT = "3010";
                NGINX_LISTEN_PORT = "80";
              };
              dependsOn = [ "geisha-sparkyfitness-server" ];
              ports = [ "127.0.0.1:13115:80" ];
            };
          };
          systemd.services.geisha-sparkyfitness-network = {
            description = "Private SparkyFitness bridge";
            serviceConfig = {
              Type = "oneshot";
              RemainAfterExit = true;
              ExecStart = "${config.virtualisation.podman.package}/bin/podman network create --ignore ${network}";
            };
          };
          systemd.services.podman-geisha-sparkyfitness-server = lib.mkMerge [
            (data.restored "sparkyfitness-server")
            data.secrets
            (rt.depends [
              "geisha-sparkyfitness-network.service"
              "geisha-sparkyfitness-postgres.service"
            ])
            {
              unitConfig.AssertPathIsDirectory = [
                "${files}/uploads"
                "${files}/backups"
              ];
            }
          ];
          systemd.services.podman-geisha-sparkyfitness-frontend = rt.depends [
            "podman-geisha-sparkyfitness-server.service"
          ];
          services.caddy.virtualHosts.${host}.extraConfig = "reverse_proxy 127.0.0.1:13115";
        })
      ];
    };
}
