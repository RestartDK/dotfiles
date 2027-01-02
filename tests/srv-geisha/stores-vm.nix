{
  pkgs,
  host,
  stores,
}:
let
  fixtures =
    (host.extendModules {
      modules = [
        {
          geisha = {
            capstone.postgres.enable = true;
            holodeck.postgres.enable = true;
            holodeck.redis.enable = true;
            flox.redis = {
              enable = true;
              appendOnly = true;
            };
          };
        }
      ];
    }).config.geisha;
  # The host storage VM checks physical disk identity. This guest tests the next
  # boundary: consumers must not create data or serve an unverified restore.
  prepare = pkgs.writeShellScript "prepare-stores" ''
    set -euo pipefail
    umask 077
    cd /srv/geisha/apps
    for item in capstone-postgres holodeck-postgres; do
      user=geisha-$item
      package=${pkgs.postgresql_15}
      if [ "$item" = capstone-postgres ]; then package=${pkgs.postgresql_18}; fi
      ${pkgs.util-linux}/bin/runuser -u "$user" -- "$package/bin/initdb" -D "/tmp/$item" -U postgres --no-sync --locale=C --auth-host=reject >/dev/null
      mv "/tmp/$item" .
    done
    for name in flox holodeck; do
      mkdir "$name-redis"
      cd "$name-redis"
      aof=no
      if [ "$name" = flox ]; then aof=yes; fi
      redis-server --port 0 --unixsocket /run/seed.sock --appendonly "$aof" --daemonize yes
      for _ in {1..100}; do
        if redis-cli -s /run/seed.sock ping >/dev/null 2>&1; then break; fi
        sleep 0.05
      done
      redis-cli -s /run/seed.sock set restored "$name"
      redis-cli -s /run/seed.sock shutdown save
      cd ..
      chown -R "redis-$name:redis-$name" "$name-redis"
    done
  '';
in
pkgs.testers.runNixOSTest {
  name = "srv-geisha-stores";
  globalTimeout = 100;
  nodes.geisha = {
    # This VM exercises native daemons, not the host's monitoring or inventory
    # modules. The combined host check evaluates those against the same stores.
    imports = [ stores ];
    geisha = {
      inherit (fixtures) postgres redis;
    };
    virtualisation.vlans = [ ];
    networking.useDHCP = false;
    environment.systemPackages = [ pkgs.postgresql_18 ];
    systemd.mounts = [
      {
        where = "/srv/geisha";
        what = "tmpfs";
        type = "tmpfs";
        options = "mode=0700,size=256M";
      }
    ];
    systemd.services.geisha-data = {
      after = [ "srv-geisha.mount" ];
      bindsTo = [ "srv-geisha.mount" ];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        ExecStart = "${pkgs.util-linux}/bin/findmnt -rn -M /srv/geisha -t tmpfs -O rw";
      };
    };
    systemd.services.sops-install-secrets = {
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        UMask = "0077";
      };
      script = ''
        head -c 32 /dev/urandom | base64 > /run/redis-test
        ${pkgs.lib.concatMapStringsSep "\n" (store: ''
          mkdir -p "$(dirname ${store.aclFile})"
          echo "user default on >$(cat /run/redis-test) ~* +@all" > ${store.aclFile}
        '') (builtins.attrValues fixtures.redis)}
      '';
    };
  };
  testScript = ''
    geisha.start()
    geisha.wait_for_unit("multi-user.target")
    geisha.wait_for_unit("geisha-data.service")
    units = ["geisha-capstone-postgres", "geisha-holodeck-postgres", "redis-flox", "redis-holodeck"]
    with subtest("No automatic initialization or start before attestation"):
        geisha.succeed("test ! -e /srv/geisha/apps; mkdir -p /srv/geisha/apps /var/lib/geisha/restored; cd /tmp && ${prepare}")
        for unit in units:
            geisha.fail(f"systemctl start {unit}")
        geisha.succeed("cd /srv/geisha/apps; for store in *; do echo synthetic > /var/lib/geisha/restored/$store; done")
    with subtest("Reject the wrong PostgreSQL major and missing AOF before serving"):
        geisha.succeed("echo 15 > /srv/geisha/apps/capstone-postgres/PG_VERSION")
        geisha.fail("systemctl start geisha-capstone-postgres")
        geisha.succeed("systemctl stop geisha-capstone-postgres; echo 18 > /srv/geisha/apps/capstone-postgres/PG_VERSION")
        manifest = "/srv/geisha/apps/flox-redis/appendonlydir/appendonly.aof.manifest"
        geisha.succeed(f"mv {manifest} {manifest}.saved")
        geisha.fail("systemctl start redis-flox")
        geisha.succeed(f"mv {manifest}.saved {manifest}; systemctl reset-failed")
    with subtest("Distinct stores, private mount, authenticated Redis and durable restart"):
        for action in ("start", "restart"):
            geisha.succeed(f"systemctl {action} " + " ".join(units))
            for port in (13201, 13202):
                geisha.succeed(f"pg_isready -q -h 127.0.0.1 -p {port}")
                geisha.fail(f"psql -w -h 127.0.0.1 -p {port} -U postgres -c 'SELECT 1'")
            for name, port in (("flox", 13206), ("holodeck", 13205)):
                geisha.succeed(f"redis-cli -p {port} ping | grep -q NOAUTH")
                geisha.succeed(f"REDISCLI_AUTH=$(cat /run/redis-test) redis-cli -p {port} get restored | grep -qx {name}")
    with subtest("Loss of verified storage stops every store"):
        geisha.succeed("systemctl stop geisha-data.service")
        geisha.fail("systemctl is-active " + " ".join(units))
  '';
}
