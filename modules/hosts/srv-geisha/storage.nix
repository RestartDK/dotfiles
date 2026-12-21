{ config, ... }:
let
  inherit (config.private.hosts.geisha) sshHostKey;
in
{
  flake.modules.nixos.srv-geisha =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      inherit (config.geisha.storage) dataWritable;
      mode = if dataWritable then "rw" else "ro";
      guard = "${pkgs.python3}/bin/python3 -I ${./_storage/storage.py}";
    in
    {
      options.geisha.storage.dataWritable = lib.mkEnableOption "writes to the verified Geisha data volume after migration";

      config = {
        environment.etc."geisha/ssh-host.pub".text = sshHostKey;
        boot.initrd.availableKernelModules = [
          "virtio_pci"
          "virtio_scsi"
          "virtio_blk"
          "sd_mod"
          "sr_mod"
          "ahci"
        ];
        fileSystems."/" = {
          device = "/dev/disk/by-label/GEISHA_ROOT";
          fsType = "ext4";
        };
        boot.loader.grub = {
          enable = true;
          efiSupport = false;
          # Generate the menu normally. Resolve the BIOS disk only at install time,
          # from root's inventory, never by enumeration order or a store secret.
          device = "nodev";
          extraInstallCommands = ''
            export PATH=${
              lib.makeBinPath [
                pkgs.util-linux
                pkgs.coreutils
              ]
            }:$PATH
            ${guard} grub ${pkgs.grub2}
          '';
        };

        systemd.services.geisha-prepare-volume = {
          description = "Check Geisha disk identities before mounting";
          path = [
            pkgs.util-linux
            pkgs.systemd
          ];
          serviceConfig = {
            Type = "oneshot";
            ExecStart = "${guard} prepare ${mode}";
          };
        };
        # Do not make remote access depend on a working volume. Re-run the
        # preflight on every mount, even after a manual unmount or failed boot.
        systemd.mounts = [
          {
            what = "/run/geisha-data-device";
            where = "/srv/geisha";
            type = "ext4";
            options = "${mode},nodev,nosuid" + lib.optionalString (!dataWritable) ",noload";
            mountConfig.DirectoryMode = "0700";
            unitConfig.DefaultDependencies = false;
            before = [ "umount.target" ];
            conflicts = [ "umount.target" ];
            requires = [ "geisha-prepare-volume.service" ];
            after = [ "geisha-prepare-volume.service" ];
          }
        ];
        systemd.services.geisha-data = {
          description = "Verify the mounted Geisha data volume";
          wantedBy = [ "multi-user.target" ];
          bindsTo = [ "srv-geisha.mount" ];
          after = [ "srv-geisha.mount" ];
          unitConfig.AssertPathIsMountPoint = "/srv/geisha";
          path = [ pkgs.util-linux ];
          serviceConfig = {
            Type = "oneshot";
            RemainAfterExit = true;
            ExecStart = "${guard} verify ${mode}";
          };
        };
      };
    };

  perSystem =
    {
      lib,
      pkgs,
      system,
      ...
    }:
    {
      checks = lib.optionalAttrs (system == "x86_64-linux") {
        srv-geisha-storage =
          pkgs.runCommand "srv-geisha-storage"
            {
              nativeBuildInputs = [
                pkgs.python3
                pkgs.openssh
                pkgs.util-linux
              ];
            }
            ''
              PYTHONPATH=${./_storage} python3 -B ${../../../tests/srv-geisha/storage_test.py}
              touch "$out"
            '';
      };
    };
}
