{ pkgs, receiver }:
let
  address = "100.64.1.1";
  clientAddress = "100.64.1.2";
  certFile = "/run/receiver/server.crt";
  sender = pkgs.writeShellScript "send-geisha-backup" ''
    export PATH=${pkgs.lib.makeBinPath (import ../../modules/server/_backup/tools.nix pkgs)}
    exec ${pkgs.bash}/bin/bash ${./send.sh} ${../../modules/server/_backup} \
      ${../../modules/hosts/srv-geisha/_backup/check.sh} ${address} \
      ${../../modules/hosts/srv-geisha/_migration/backup.sh} ${./migration/backup.sh}
  '';
in
pkgs.testers.runNixOSTest {
  name = "srv-geisha-receiver";
  globalTimeout = 180;

  nodes.hatchi =
    { config, lib, ... }:
    {
      imports = [ receiver ];
      geishaReceiver = {
        inherit address clientAddress certFile;
        keyFile = "/run/receiver/server.key";
        htpasswdFile = "/run/receiver/htpasswd";
        passwordFile = "/run/recovery-password";
      };
      networking.useDHCP = false;
      virtualisation.memorySize = 2048;
      systemd.timers.geisha-verify.wantedBy = lib.mkForce [ ];
      systemd.timers.geisha-prune.wantedBy = lib.mkForce [ ];
      environment.etc."recovery-test.yml".source = pkgs.replaceVars ./recovery-rules.yml.in {
        rules = builtins.toJSON config.services.prometheus.ruleFiles;
        metric = "geisha_restored_snapshot_seconds";
        alert = "GeishaRecoveryOverdue";
      };
      virtualisation = {
        vlans = [ ];
        qemu.networkingOptions = lib.mkForce [ "-nic none" ];
        fileSystems."/srv" = {
          device = "tmpfs";
          fsType = "tmpfs";
          options = [ "nofail" ];
        };
      };
      environment.systemPackages = [
        pkgs.curl
        pkgs.iproute2
        pkgs.restic
        pkgs.prometheus.cli
      ];

      # Supply the device and ephemeral credentials before socket activation.
      systemd.services.receiver-fixture = {
        wantedBy = [ "sysinit.target" ];
        before = [
          "sysinit.target"
          "restic-rest-server.socket"
        ];
        after = [ "systemd-udevd.service" ];
        unitConfig.DefaultDependencies = false;
        serviceConfig.Type = "oneshot";
        path = [
          pkgs.iproute2
          pkgs.openssl
        ];
        script = ''
          umask 077
          openssl rand -hex 16 > /run/client-password
          openssl rand -hex 16 > /run/repository-password
          openssl rand -hex 16 > /run/recovery-password
          install -d -m 0750 -g restic /run/receiver
          cd /run/receiver
          ${pkgs.apacheHttpd}/bin/htpasswd -Bci htpasswd geisha < /run/client-password
          for name in server unrelated; do
            openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -noenc \
              -subj /CN=receiver.test -addext subjectAltName=IP:${address} \
              -keyout "$name.key" -out "$name.crt"
          done
          chgrp restic htpasswd server.crt server.key
          chmod 0440 htpasswd server.crt server.key
          ip link add tailscale0 type veth peer name client0
          ip addr add ${address}/24 dev tailscale0
          ip link set tailscale0 up
        '';
      };
    };

  testScript = ''
    import json

    hatchi.start()
    hatchi.wait_for_unit("multi-user.target")
    hatchi.wait_for_unit("restic-rest-server.socket")
    hatchi.succeed(
        "mountpoint -q /srv",
        "ip netns add client",
        "ip link set client0 netns client",
        "ip -n client addr add ${clientAddress}/24 dev client0",
        "ip -n client addr add 100.64.1.3/24 dev client0",
        "ip -n client link set client0 name tailscale0",
        "ip -n client link set tailscale0 up",
        "ip netns add lan",
        "ip link add lan0 type veth peer name peer0 netns lan",
        "ip addr add 192.0.2.1/24 dev lan0",
        "ip link set lan0 up",
        "ip -n lan addr add 192.0.2.2/24 dev peer0",
        "ip -n lan link set peer0 up",
        "ip -n lan route add ${address}/32 via 192.0.2.1",
    )
    endpoint = "https://${address}:8000"
    client = "ip netns exec client"
    curl = f"{client} curl --max-time 5 -sS -o /dev/null -w '%{{http_code}}'"
    login = "-u geisha:$(cat /run/client-password)"
    restic = (f"{client} env RESTIC_REST_USERNAME=geisha RESTIC_REST_PASSWORD=$(cat /run/client-password) "
              f"RESTIC_PASSWORD_FILE=/run/repository-password restic --no-cache "
              f"--cacert ${certFile} -r rest:{endpoint}/geisha/")

    with subtest("Only the pinned certificate and authenticated repository are accepted"):
        hatchi.succeed(f"{restic} init", "test -s /srv/restic/geisha/config")
        assert hatchi.succeed("stat -c %U:%G:%a /srv/restic").strip() == "restic:restic:750"
        for trust in ["", "--cacert /run/receiver/unrelated.crt"]:
            status, _ = hatchi.execute(f"{curl} {trust} {endpoint}/geisha/config")
            assert status == 60, status  # curl: peer certificate verification failed
        trusted = f"{curl} --cacert ${certFile}"
        assert hatchi.succeed(f"{trusted} {login} {endpoint}/geisha/config").strip() == "200"
        for auth in ["", "-u geisha:incorrect"]:
            assert hatchi.succeed(f"{trusted} {auth} {endpoint}/geisha/config").strip() == "401"
        denied = hatchi.succeed(f"{trusted} {login} -X POST {endpoint}/other/?create=true").strip()
        assert denied in ("401", "403"), denied
        hatchi.succeed("test ! -e /srv/restic/other")

    with subtest("A client cannot forget its snapshot and can still restore it without a cache"):
        hatchi.succeed("echo fixture > /payload", f"{restic} backup /payload")
        snapshot = json.loads(hatchi.succeed(f"{restic} snapshots --json"))[0]["id"]
        # Check the result on the server, not just how forget reports a failed removal.
        hatchi.execute(f"{restic} forget {snapshot}")
        denied = hatchi.succeed(f"{trusted} {login} -X DELETE {endpoint}/geisha/snapshots/{snapshot}").strip()
        assert denied == "403", denied
        hatchi.succeed(f"{restic} restore {snapshot} --target /restored", "cmp /payload /restored/payload")

    with subtest("No wildcard listener, other tailnet client, or LAN route reaches the receiver"):
        listeners = hatchi.succeed("ss -H -ltn 'sport = :8000'")
        assert [line.split()[3] for line in listeners.splitlines()] == ["${address}%tailscale0:8000"], listeners
        for peer, source, target in [
            ("client", "100.64.1.3", "${address}"),
            ("lan", "192.0.2.2", "192.0.2.1"),
            ("lan", "192.0.2.2", "${address}"),
        ]:
            ns = f"ip netns exec {peer}"
            hatchi.succeed(f"{ns} ping -I {source} -c 1 -W 2 {target}")
            status, _ = hatchi.execute(f"{ns} curl --interface {source} --max-time 2 -sS https://{target}:8000/")
            assert status in (7, 28), (peer, source, target, status)  # refused or timed out, not a TLS error

    with subtest("Hatchi restores and prunes independently even with Geisha offline"):
        hatchi.succeed(
            f"{restic} key add --new-password-file /run/recovery-password",
            "install -d -m0700 /run/geisha-onepassword",
            "install -m0400 /run/client-password /run/geisha-onepassword/restic-rest-password",
            "install -m0400 /run/repository-password /run/geisha-onepassword/restic-password",
            "install -m0400 ${certFile} /run/geisha-onepassword/restic-ca",
            f"umask 077; echo rest:{endpoint}/geisha/ > /run/geisha-onepassword/restic-repository",
            f"{client} ${sender}",
            "test -s /sender-metrics/backup.prom",
            "ip -n client link set tailscale0 down",
            "rm -rf /run/geisha-onepassword /run/client-password /run/repository-password /fixture",
            "systemctl start geisha-prune.service",
            "grep -q '^geisha_restored_snapshot_seconds ' /var/lib/geisha-recovery-metrics/restore.prom",
            "promtool test rules /etc/recovery-test.yml",
        )
        local = "restic --no-cache -r /srv/restic/geisha --password-file /run/recovery-password"
        snapshots = json.loads(hatchi.succeed(f"{local} snapshots --json --host srv-geisha"))
        native = [entry["time"][:10] for entry in snapshots if entry["tags"] == ["geisha-native"]]
        assert sorted(native)[:2] == ["2020-01-01", "2020-01-03"] and len(native) == 3, native
        assert any(entry["tags"] == ["geisha-evidence"] for entry in snapshots)
        migration = hatchi.succeed("cat /run/verified-migration-id").strip()
        assert any(entry["id"] == migration and entry["tags"] == ["geisha-migration"] for entry in snapshots)
        hatchi.succeed(f"systemctl start geisha-migration@{migration}.service")
        hatchi.succeed(f"{local} check --read-data")
        hatchi.fail(f"systemctl start geisha-migration@{snapshot}.service")
        hatchi.succeed("test -z \"$(ls -A /srv/geisha-drills)\"")

    with subtest("An unavailable /srv mount cannot redirect backups to the root filesystem"):
        hatchi.succeed(
            "systemctl stop restic-rest-server.service restic-rest-server.socket",
            "systemctl mask --runtime --now srv.mount",
            "test ! -e /srv/restic",
            # Even a writable directory underneath the mount must not suffice.
            "install -d -m 0750 -o restic -g restic /srv/restic",
        )
        hatchi.fail("mountpoint -q /srv")
        hatchi.execute("systemctl start restic-rest-server.service")
        hatchi.fail("systemctl is-active restic-rest-server.service")
        hatchi.succeed("test -z \"$(ls -A /srv/restic)\"")
  '';
}
