{ pkgs, storage }:
let
  inventory = {
    product_uuid = "00000000-0000-0000-0000-000000000001";
    root_uuid = "00000000-0000-0000-0000-000000000002";
    data_uuid = "00000000-0000-0000-0000-000000000003";
    system_disk = "/dev/disk/by-id/virtio-geisha-test";
    root_partition = "/dev/disk/by-id/virtio-geisha-test-part1";
  };
in
pkgs.testers.runNixOSTest {
  name = "srv-geisha-storage-vm";
  globalTimeout = 180;

  nodes.geisha =
    { lib, ... }:
    {
      imports = [ storage ];
      boot.loader.grub.enable = lib.mkForce false;
      networking.useDHCP = false;
      nix.enable = false;
      virtualisation = {
        useBootLoader = false;
        useEFIBoot = false;
        useNixStoreImage = true;
        sharedDirectories = lib.mkForce { };
        vlans = [ ];
        diskImage = null;
        useDefaultFilesystems = false;
        fileSystems."/" = {
          device = "/dev/disk/by-label/GEISHA_ROOT";
          fsType = "ext4";
        };
        qemu = {
          networkingOptions = lib.mkForce [ "-nic none" ];
          options = [ "-uuid ${inventory.product_uuid}" ];
          drives = [
            {
              file = "system.img";
              driveExtraOpts.format = "raw";
              deviceExtraOpts.serial = "geisha-test";
            }
          ];
        };
      };

      systemd.tmpfiles.rules = [
        "d /boot 0755 root root -"
        "d /var/lib/geisha 0700 root root -"
        "f /var/lib/geisha/storage.json 0600 root root - ${builtins.toJSON inventory}"
      ];
      systemd.services.geisha-consumer = {
        wantedBy = [ "multi-user.target" ];
        bindsTo = [ "geisha-data.service" ];
        after = [ "geisha-data.service" ];
        serviceConfig = {
          Type = "oneshot";
          RemainAfterExit = true;
          ExecStart = "${pkgs.coreutils}/bin/touch /run/consumer-started";
        };
      };
    };

  testScript = ''
    import os
    import subprocess

    # Only regular sparse files inside the driver's private state directory.
    root = geisha.state_dir / "system.img"
    data = geisha.state_dir / "data.img"
    mkfs = "${pkgs.e2fsprogs}/bin/mkfs.ext4"
    with root.open("xb") as image:
        image.truncate(38 << 30)
    subprocess.run(["${pkgs.lib.getExe' pkgs.util-linux "sfdisk"}", root],
                   input=b"label: dos\nstart=2048, type=83\n", check=True)
    subprocess.run([mkfs, "-F", "-E", "offset=1048576,nodiscard", "-L", "GEISHA_ROOT",
                    "-U", "${inventory.root_uuid}", root, "1G"], check=True)

    with data.open("xb") as image:
        image.truncate(60 << 30)
    subprocess.run([mkfs, "-U", "${inventory.data_uuid}", data, "64M"], check=True)
    os.environ["QEMU_OPTS"] = "-drive file=data.img,format=raw,if=virtio"

    with subtest("Verified disk mounts without journal replay before consumers run"):
        geisha.start()
        geisha.wait_for_unit("multi-user.target")
        geisha.wait_for_unit("geisha-data.service")
        geisha.wait_for_unit("geisha-consumer.service")
        geisha.succeed("test ! -e /sys/firmware/efi && test -e /run/consumer-started")
        options = set(geisha.succeed("findmnt -rn -M /srv/geisha -o OPTIONS").strip().split(","))
        assert {"ro", "nosuid", "nodev"} <= options
        assert {"noload", "norecovery"} & options
        geisha.fail("touch /srv/geisha/write-test")
        geisha.succeed("systemctl stop srv-geisha.mount")
        geisha.fail("systemctl is-active geisha-data.service geisha-consumer.service")
        geisha.shutdown()

    def expect_recovery() -> None:
        geisha.start()
        geisha.wait_for_unit("getty@tty1.service")
        geisha.wait_for_unit("multi-user.target")
        geisha.succeed("systemctl is-failed geisha-prepare-volume.service")
        geisha.fail("mountpoint -q /srv/geisha")
        geisha.fail("systemctl is-active geisha-data.service geisha-consumer.service")
        geisha.fail("test -e /run/consumer-started")

    with subtest("A matching UUID on an undersized disk is rejected"):
        with data.open("r+b") as image:
            image.truncate(64 << 20)
        expect_recovery()
        geisha.succeed("test -b /dev/disk/by-uuid/${inventory.data_uuid}")
        geisha.shutdown()

    with subtest("Detached volume leaves the recovery console available"):
        del os.environ["QEMU_OPTS"]
        expect_recovery()
        geisha.fail("test -b /dev/disk/by-uuid/${inventory.data_uuid}")
  '';
}
