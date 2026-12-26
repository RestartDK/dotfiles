{ pkgs, host }:
let
  inherit (pkgs) lib;
  # Evaluate the real host, without building a deployable profile or starting any unit.
  withApps =
    geisha:
    (host.extendModules {
      modules = [
        {
          inherit geisha;
          # Caddy opens access logs during validation, before serving a request.
          services.caddy.logDir = "/tmp/caddy";
        }
      ];
    }).config;
  stores = [
    "capstone"
    "dandori"
    "flox"
    "holodeck"
    "sparkyfitness"
    "umami"
  ];
  dbUnits = map (name: "geisha-${name}-postgres") stores ++ [
    "redis-flox"
    "redis-holodeck"
  ];
  restored = withApps (
    lib.recursiveUpdate
      (lib.genAttrs stores (_: {
        postgres.enable = true;
      }))
      {
        storage.dataWritable = true;
        flox.redis.enable = true;
        holodeck.redis.enable = true;
      }
  );
  # The two stores may be restored in either order, without starting their writers.
  partial = withApps {
    storage.dataWritable = true;
    flox.redis = {
      enable = true;
      appendOnly = true;
    };
    holodeck.postgres.enable = true;
  };
  rollout = {
    storage.dataWritable = true;
    capstone.enable = true;
    dandori.enable = true;
    holodeck.enable = true;
    flox.enable = true;
    oncall.enable = true;
    offline-leetcode.enable = true;
    signscribe.enable = true;
    rustdesk = {
      enable = true;
      relayHost = "relay.example.invalid";
    };
    sparkyfitness.enable = true;
    umami.enable = true;
    excalidraw.enable = true;
  };
  initial = withApps (
    rollout
    // {
      sites."ml.flox.danielkumlin.com".visibility = "internal";
      sites."holodeck.danielkumlin.com".visibility = "tailnet";
    }
  );
  full = withApps (
    lib.recursiveUpdate rollout {
      capstone.exports = true;
      holodeck.textToSpeech = true;
      flox = {
        openai = true;
        voice = true;
        classifier.enable = true;
        simulator.enable = true;
        worker.enable = true;
        redis.appendOnly = true;
      };
      umami.twoFactor = true;
      # The loopback health site rejects /verify. Assert that rejection reaches
      # each protected client rather than the SPA or an upstream application.
      bugpoint = {
        enable = true;
        authPort = 9080;
      };
      complai = {
        enable = true;
        authPort = 9080;
      };
    }
  );
  native = map (name: "geisha-${name}") [
    "capstone"
    "dandori-server"
    "flox-backend"
    "flox-ml"
    "holodeck-webapp"
    "holodeck-backend"
    "offline-leetcode"
    "oncall-server"
    "signscribe"
  ];
  restricted = [
    "geisha-complai"
    "geisha-bugpoint-mcp"
  ];
  extra = [
    "geisha-flox-classifier"
    "geisha-flox-simulator"
    "geisha-flox-worker"
  ]
  ++ restricted;
  upstream = [
    "rustdesk-signal"
    "rustdesk-relay"
    "umami"
    "sparkyfitness"
  ];
  gated =
    dbUnits
    ++ restricted
    ++ [
      "geisha-flox-classifier"
      "rustdesk-signal"
      "rustdesk-relay"
      "sparkyfitness"
    ];
  absent = cfg: names: lib.all (name: !(builtins.hasAttr name cfg.systemd.services)) names;
  unit = name: full.systemd.units."${name}.service";
  allUnits = native ++ extra ++ dbUnits ++ upstream;
  sorted = lib.sort builtins.lessThan;
  monitored =
    cfg: names:
    sorted cfg.server.monitoring.units
    == sorted (host.config.server.monitoring.units ++ map (n: "${n}.service") names);
  groupNames = cfg: kind: sorted cfg.geisha.backup.${kind};
  persistentFiles = [
    "rustdesk"
    "sparkyfitness"
    "umami"
    "uploads"
  ];
  routes = cfg: cfg.services.caddy.virtualHosts;
  localRoute = name: (routes full)."${name}.danielkumlin.com".extraConfig;
  checkGate =
    name:
    let
      svc = full.systemd.services.${name};
    in
    lib.elem "srv-geisha.mount" svc.bindsTo
    && lib.elem "geisha-data.service" svc.bindsTo
    && svc.unitConfig.AssertPathIsReadWrite == "/srv/geisha"
    && lib.any (lib.hasPrefix "/var/lib/geisha/restored/") svc.unitConfig.AssertFileNotEmpty;
in
assert absent host.config (native ++ extra ++ dbUnits ++ upstream);
assert absent partial (
  native
  ++ extra
  ++ upstream
  ++ [
    "geisha-flox-postgres"
    "redis-holodeck"
  ]
);
assert !(host.config.sops.secrets ? "flox/redis-acl");
assert
  builtins.attrNames (removeAttrs partial.sops.secrets (builtins.attrNames host.config.sops.secrets))
  == [
    "flox/redis-acl"
  ];
assert
  partial.systemd.services.redis-flox.serviceConfig.LoadCredential == [
    "users.acl:/run/secrets/flox/redis-acl"
  ];
assert !(initial.sops.secrets ? "capstone/export-secret");
assert !(initial.sops.secrets ? "holodeck/elevenlabs-api-key");
assert !(initial.server.apps.capstone.secretEnvironment ? EXPORT_SECRET);
assert !(initial.server.apps.holodeck-backend.secretEnvironment ? ELEVENLABS_API_KEY);
assert
  initial.systemd.services.geisha-flox-backend.serviceConfig.LoadCredential == [
    "env-DATABASE_URL:/run/secrets/flox/database-url"
  ];
assert
  full.server.apps.capstone.secretEnvironment.EXPORT_SECRET == "/run/secrets/capstone/export-secret";
assert
  full.server.apps.holodeck-backend.secretEnvironment.ELEVENLABS_API_KEY
  == "/run/secrets/holodeck/elevenlabs-api-key";
assert
  full.server.apps.flox-backend.secretEnvironment.OPENAI_API_KEY
  == "/run/secrets/flox/openai-api-key";
assert
  full.server.apps.flox-backend.secretEnvironment.ELEVENLABS_WEBHOOK_SECRET
  == "/run/secrets/flox/elevenlabs-webhook-secret";
assert !(full.server.apps.flox-backend.secretEnvironment ? REDIS_URL);
assert !(initial.sops.secrets ? "umami/two-factor-encryption-key");
assert lib.elem "twoFactorEncryptionKey:/run/secrets/umami/two-factor-encryption-key"
  full.systemd.services.umami.serviceConfig.LoadCredential;
assert
  full.sops.secrets."flox/database-url".restartUnits == [
    "geisha-flox-backend.service"
    "geisha-flox-worker.service"
  ];
assert
  sorted full.systemd.services.geisha-flox-worker.serviceConfig.LoadCredential == [
    "env-DATABASE_URL:/run/secrets/flox/database-url"
    "env-REDIS_URL:/run/secrets/flox/redis-url"
  ];
assert lib.all
  (
    name:
    lib.elem "gpc_creds.json:/run/secrets/${name}/gpc-creds-json"
      full.systemd.services."geisha-${name}".serviceConfig.LoadCredential
  )
  [
    "offline-leetcode"
    "signscribe"
  ];
assert full.services.sparkyfitness.environmentFile == "/run/secrets/sparkyfitness/environment-file";
assert lib.all (
  secret:
  lib.all (
    unitName:
    lib.elem "sops-install-secrets.service"
      full.systemd.services.${lib.removeSuffix ".service" unitName}.after
  ) secret.restartUnits
) (builtins.attrValues full.sops.secrets);
assert partial.services.redis.servers.flox.appendOnly;
assert partial.systemd.services ? geisha-holodeck-postgres;
assert groupNames partial "postgres" == [ "holodeck" ];
assert groupNames partial "redis" == [ "flox" ];
assert absent restored (native ++ extra ++ upstream);
assert lib.all (name: builtins.hasAttr name restored.systemd.services) dbUnits;
assert absent initial (extra ++ [ "geisha-playora" ]);
assert monitored restored dbUnits;
assert monitored initial (native ++ dbUnits ++ upstream);
assert monitored full allUnits;
assert groupNames restored "postgres" == sorted stores;
assert
  groupNames restored "redis" == [
    "flox"
    "holodeck"
  ];
assert groupNames restored "files" == [ ];
assert groupNames initial "files" == sorted persistentFiles;
assert
  groupNames full "files" == sorted (
    persistentFiles
    ++ [
      "flox-classifier"
      "bugpoint-mcp"
      "complai"
    ]
  );
assert restored.server.monitoring.http == host.config.server.monitoring.http;
assert restored.server.monitoring.tcp.sparkyfitness-postgres == "127.0.0.1:13208";
assert restored.server.monitoring.tcp.flox-redis == "127.0.0.1:13206";
assert full.server.monitoring.http.sparkyfitness == "http://127.0.0.1:13115/api/health";
assert full.server.monitoring.http.holodeck-webapp == "http://127.0.0.1:13103/api/health";
assert !(initial.server.monitoring.http ? bugpoint-mcp) && !(full.server.monitoring.http ? playora);
assert !(restored.geisha.sites ? "sparkyfitness.danielkumlin.com");
assert !(initial.geisha.sites ? "api.bugpoint.danielkumlin.com");
assert !((routes initial) ? "ml.flox.danielkumlin.com");
assert !((routes initial) ? "http://ml.flox.danielkumlin.com");
assert (routes initial) ? "flox.danielkumlin.com" && (routes initial) ? "api.flox.danielkumlin.com";
assert initial.geisha.sites."flox.danielkumlin.com".visibility == "public";
assert initial.geisha.sites."holodeck.danielkumlin.com".visibility == "tailnet";
assert (routes initial) ? "http://holodeck.danielkumlin.com";
assert initial.geisha.sites."api.holodeck.danielkumlin.com".visibility == "public";
assert initial.server.monitoring.http.flox-ml == "http://127.0.0.1:13105/health";
assert (routes full) ? "ml.flox.danielkumlin.com";
assert (routes full)."sparkyfitness.danielkumlin.com".logFormat == null;
assert lib.all (item: item.assertion) initial.assertions;
assert lib.all checkGate gated;
assert !full.services.postgresql.enable && !full.services.rustdesk-server.openFirewall;
assert full.networking.firewall.allowedTCPPorts == host.config.networking.firewall.allowedTCPPorts;
assert !full.virtualisation.podman.enable && !full.virtualisation.docker.enable;
assert full.virtualisation.oci-containers.containers == { };
assert !full.services.nginx.enable && !(full.systemd.services ? sparkyfitness-db-init);
assert lib.elem "geisha-sparkyfitness-postgres.service" full.systemd.services.sparkyfitness.bindsTo;
assert lib.all (
  name: lib.hasInfix "WASI_PYTHON=" full.systemd.services.${name}.serviceConfig.ExecStart
) restricted;
assert lib.all (item: item.assertion) full.assertions;
pkgs.runCommand "srv-geisha-apps"
  {
    nativeBuildInputs = [
      pkgs.caddy
      pkgs.curl
    ];
    caddyfile = full.services.caddy.configFile;
    mixed = initial.services.caddy.configFile;
    frontend = full.services.sparkyfitness.frontendPackage;
    localSite = pkgs.writeText "apps.Caddyfile" ''
      {
        admin off
      }
      http://127.0.0.1:9080 {
        ${(routes full)."http://localhost:9080".extraConfig}
      }
      http://127.0.0.1:9081 {
        ${localRoute "sparkyfitness"}
      }
      http://127.0.0.1:9082 {
        ${localRoute "bugpoint"}
      }
      http://127.0.0.1:9083 {
        ${localRoute "api.bugpoint"}
      }
      http://127.0.0.1:9084 {
        ${localRoute "complai"}
      }
      http://127.0.0.1:9085 {
        ${localRoute "oncall"}
      }
    '';
    units = map (name: "${(unit name).unit}/${name}.service") allUnits;
  }
  ''
    export HOME=$TMPDIR
    caddy validate --config "$caddyfile" --adapter caddyfile
    caddy validate --config "$mixed" --adapter caddyfile
    for path in $units; do
      grep -q '^ExecStart=' "$path"
    done

    # An offline API must never be replaced with a successful SPA response.
    caddy run --config "$localSite" --adapter caddyfile &
    server=$!
    trap 'kill "$server"' EXIT
    site=http://127.0.0.1:9081
    curl -fsS --retry 5 --retry-connrefused --retry-delay 1 "$site/dashboard" | cmp - "$frontend/index.html"
    for path in api/health uploads/test health-data/steps mcp .well-known/oauth-protected-resource/mcp .well-known/openid-configuration; do
      test "$(curl -s -o /dev/null -w '%{http_code}' "$site/$path")" = 502
    done
    test "$(curl -s -o /dev/null -w '%{http_code}' "$site/assets/missing.js")" = 404
    for port in 9082 9083 9084; do
      test "$(curl -s -o /dev/null -w '%{http_code}' "http://127.0.0.1:$port/")" = 404
    done
    test "$(curl -s -o /dev/null -w '%{http_code}' http://127.0.0.1:9085/api/health)" = 502
    test "$(curl -s -o /dev/null -w '%{http_code}' http://127.0.0.1:9085/dashboard)" = 200
    touch "$out"
  ''
