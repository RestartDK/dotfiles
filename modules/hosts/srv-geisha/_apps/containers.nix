{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.my.geishaApps;
  images = import ./images.nix;
  data = import ./data.nix;
  inherit (data) root;
  enabled = name: builtins.elem name cfg.stacks;
  runtime = name: "${cfg.runtimeDirectory}/${name}.env";
  publish = host: port: "127.0.0.1:${toString host}:${toString port}";
  database = image: major: port: {
    inherit image major port;
    target = if major == 18 then "/var/lib/postgresql" else "/var/lib/postgresql/data";
    versionFile = if major == 18 then "18/docker/PG_VERSION" else "PG_VERSION";
  };
  databases = {
    capstone-postgres = database images.postgres18 18 13201;
    holodeck-postgres = database images.postgres15 15 13202;
    flox-postgres = database images.postgres15 15 13203;
    dandori-postgres = database images.postgres15 15 13204;
    # The host backup client needs a local endpoint; the stacks use bridge DNS.
    umami-postgres = database images.umamiDb 15 13207;
    sparkyfitness-postgres = database images.sparkyDb 18 13208;
  };
  redisPorts = {
    holodeck-redis = 13205;
    flox-redis = 13206;
  };
  stores = lib.unique cfg.stores;
  postgres = lib.filterAttrs (name: _: builtins.elem name stores) databases;
  redis = lib.filterAttrs (name: _: builtins.elem name stores) redisPorts;
  mkDb = name: db: {
    inherit (db) image;
    environmentFiles = [ (runtime name) ];
    volumes = [ "${root}/${name}:${db.target}" ];
    ports = [ (publish db.port 5432) ];
    extraOptions = [
      ''--health-cmd=pg_isready -q -U "$POSTGRES_USER" -d "$POSTGRES_DB"''
      "--health-interval=5s"
      "--health-start-period=60s"
      "--stop-timeout=90"
    ];
    podman.sdnotify = "healthy";
  };
  mkRedis = name: port: {
    image = images.redis7;
    cmd = [
      "redis-server"
      "/etc/redis.conf"
    ];
    volumes = [
      "${root}/${name}:/data"
      "${cfg.runtimeDirectory}/${name}.conf:/etc/redis.conf:ro"
    ];
    ports = [ (publish port 6379) ];
    # Reject unauthenticated service instead of passing a password in argv.
    extraOptions = [
      "--health-cmd=redis-cli ping | grep -q NOAUTH"
      "--health-interval=5s"
    ];
    podman.sdnotify = "healthy";
  };
  rustdesk = role: ports: {
    image = images.rustdesk;
    cmd = [ role ];
    volumes = [ "${root}/rustdesk:/root" ];
    ports = map (port: "${cfg.rustdeskBind}:${port}") ports;
    dependsOn = lib.optional (role == "hbbs") "geisha-hbbr";
  };
  containers =
    lib.mapAttrs mkDb postgres
    // lib.mapAttrs mkRedis redis
    // lib.optionalAttrs (enabled "rustdesk") {
      hbbr = rustdesk "hbbr" [
        "21117:21117"
        "21119:21119"
      ];
      hbbs = rustdesk "hbbs" [
        "21115:21115"
        "21116:21116"
        "21116:21116/udp"
        "21118:21118"
      ];
    }
    // lib.optionalAttrs (enabled "excalidraw") {
      excalidraw = {
        image = images.excalidraw;
        ports = [ (publish 13113 80) ];
      };
    }
    // lib.optionalAttrs (enabled "umami") {
      umami = {
        image = images.umami;
        environmentFiles = [ (runtime "umami") ];
        dependsOn = [ "geisha-umami-postgres" ];
        ports = [ (publish 13114 3000) ];
      };
    }
    // lib.optionalAttrs (enabled "sparkyfitness") {
      sparkyfitness-server = {
        image = images.sparkyServer;
        environmentFiles = [ (runtime "sparkyfitness-server") ];
        environment = {
          SPARKY_FITNESS_DB_HOST = "geisha-sparkyfitness-postgres";
          SPARKY_FITNESS_DB_PORT = "5432";
          SPARKY_FITNESS_FRONTEND_URL = "https://sparkyfitness.danielkumlin.com";
        };
        dependsOn = [ "geisha-sparkyfitness-postgres" ];
        volumes = [
          "${root}/sparkyfitness/uploads:/app/SparkyFitnessServer/uploads"
          "${root}/sparkyfitness/backups:/app/SparkyFitnessServer/backup"
        ];
        extraOptions = [ "--stop-timeout=20" ];
      };
      sparkyfitness-frontend = {
        image = images.sparkyFrontend;
        environment = {
          SPARKY_FITNESS_FRONTEND_URL = "https://sparkyfitness.danielkumlin.com";
          SPARKY_FITNESS_SERVER_HOST = "geisha-sparkyfitness-server";
          SPARKY_FITNESS_SERVER_PORT = "3010";
          NGINX_LISTEN_PORT = "80";
        };
        dependsOn = [ "geisha-sparkyfitness-server" ];
        ports = [ (publish 13115 80) ];
      };
    };
  # Container DNS is scoped to a single application, never the default bridge.
  network =
    name:
    "geisha-"
    + (
      if
        builtins.elem name [
          "hbbs"
          "hbbr"
        ]
      then
        "rustdesk"
      else
        builtins.head (lib.splitString "-" name)
    );
  networks = lib.unique (map network (builtins.attrNames containers));
  networkUnit =
    net:
    lib.nameValuePair "${net}-network" {
      description = "Podman bridge for ${net}";
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        ExecStart = "${config.virtualisation.podman.package}/bin/podman network create --ignore ${net}";
      };
    };
  guard =
    name:
    if postgres ? ${name} then
      let
        db = postgres.${name};
      in
      ''
        test "$(cat ${root}/${name}/${db.versionFile})" = ${toString db.major}
      ''
    else if redis ? ${name} then
      ''
        test -s ${root}/${name}/dump.rdb
        test -s ${cfg.runtimeDirectory}/${name}.conf
      ''
    else if
      builtins.elem name [
        "hbbs"
        "hbbr"
      ]
    then
      ''
        test -s ${root}/rustdesk/id_ed25519
        test -s ${root}/rustdesk/id_ed25519.pub
      ''
    else if name == "sparkyfitness-server" then
      ''
        test -d ${root}/sparkyfitness/uploads
        test -d ${root}/sparkyfitness/backups
      ''
    else
      "";
  containerUnit =
    name: _:
    let
      dependency = "${network name}-network.service";
      check = guard name;
    in
    lib.nameValuePair "podman-geisha-${name}" {
      requires = [ dependency ];
      after = [ dependency ] ++ lib.optionals (check != "") data.units;
      bindsTo = lib.optionals (check != "") data.units;
      unitConfig = lib.optionalAttrs (check != "") (
        data.assertions (
          if
            builtins.elem name [
              "hbbs"
              "hbbr"
            ]
          then
            "rustdesk"
          else
            name
        )
      );
      serviceConfig = lib.optionalAttrs (check != "") {
        ExecStartPre = lib.mkBefore [
          (pkgs.writeShellScript "check-${name}" ''
            set -eu
            ${check}
          '')
        ];
      };
    };
  sites = {
    excalidraw = 13113;
    umami = 13114;
    sparkyfitness = 13115;
  };
in
{
  options.my.geishaApps.rustdeskBind = lib.mkOption {
    type = lib.types.str;
    default = "127.0.0.1";
    description = "RustDesk host bind address. Only change after host ingress review.";
  };
  config = {
    my.geishaApps.stores =
      lib.optional (enabled "umami") "umami-postgres"
      ++ lib.optional (enabled "sparkyfitness") "sparkyfitness-postgres";
    virtualisation.oci-containers = lib.mkIf (containers != { }) {
      backend = "podman";
      containers = lib.mapAttrs' (
        name: spec: lib.nameValuePair "geisha-${name}" (spec // { networks = [ (network name) ]; })
      ) containers;
    };
    systemd.services =
      lib.listToAttrs (map networkUnit networks) // lib.mapAttrs' containerUnit containers;
    services.caddy.virtualHosts = lib.mapAttrs' (
      name: port:
      lib.nameValuePair "${name}.danielkumlin.com" {
        extraConfig = "reverse_proxy 127.0.0.1:${toString port}";
      }
    ) (lib.filterAttrs (name: _: enabled name) sites);
  };
}
