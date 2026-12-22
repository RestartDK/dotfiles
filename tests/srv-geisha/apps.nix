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
  initial = withApps rollout;
  full = withApps (
    lib.recursiveUpdate rollout {
      flox = {
        classifier.enable = true;
        simulator.enable = true;
        worker.enable = true;
        redis.appendOnly = true;
      };
      umami.twoFactor = true;
      bugpoint = {
        enable = true;
        authPort = 13300;
      };
      complai = {
        enable = true;
        authPort = 13300;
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
assert absent restored (native ++ extra ++ upstream);
assert lib.all (name: builtins.hasAttr name restored.systemd.services) dbUnits;
assert absent initial (extra ++ [ "geisha-playora" ]);
assert !(initial.services.caddy.virtualHosts ? "api.bugpoint.danielkumlin.com");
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
    frontend = full.services.sparkyfitness.frontendPackage;
    localSite = pkgs.writeText "sparkyfitness.Caddyfile" ''
      {
        admin off
      }
      http://127.0.0.1:9081 {
        ${full.services.caddy.virtualHosts."sparkyfitness.danielkumlin.com".extraConfig}
      }
    '';
    units = map (name: "${(unit name).unit}/${name}.service") (native ++ extra ++ dbUnits ++ upstream);
  }
  ''
    export HOME=$TMPDIR
    caddy validate --config "$caddyfile" --adapter caddyfile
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
    touch "$out"
  ''
