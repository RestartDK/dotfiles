{ config, ... }:
{
  flake.modules.nixos.geisha-storage =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      inherit (config.geisha.storage) dataWritable;
      mode = if dataWritable then "rw" else "ro";
      guard = lib.getExe (
        pkgs.writeShellApplication {
          name = "geisha-storage";
          inheritPath = false;
          runtimeInputs = [
            pkgs.coreutils
            pkgs.findutils
            pkgs.jq
            pkgs.systemd
            pkgs.util-linux
          ];
          text = ''
            storage=${./_storage}
            ${builtins.readFile ./_storage/checks.sh}
            ${builtins.readFile ./_storage/guard.sh}
          '';
        }
      );
    in
    {
      options.geisha.storage.dataWritable = lib.mkEnableOption "writes to the verified Geisha data volume after migration";

      config = {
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
          # Only the guard may install GRUB to the verified BIOS disk.
          device = "nodev";
          extraInstallCommands = "${guard} grub ${pkgs.grub2}";
        };

        systemd.services.geisha-prepare-volume = {
          description = "Check Geisha disk identities before mounting";
          serviceConfig = {
            Type = "oneshot";
            ExecStart = "${guard} prepare ${mode}";
          };
        };
        # A missing data volume must not block remote recovery.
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
        srv-geisha-storage-vm = import ../../../tests/srv-geisha/storage-vm.nix {
          inherit pkgs;
          storage = config.flake.modules.nixos.geisha-storage;
        };
        srv-geisha-storage =
          pkgs.runCommand "srv-geisha-storage"
            {
              nativeBuildInputs = [
                pkgs.jq
                pkgs.openssh
                pkgs.util-linux
              ];
            }
            ''
              bash ${../../../tests/srv-geisha/storage.sh} ${./_storage} ${./_migration/install.sh} \
                ${../../../tests/srv-geisha/migration/install.sh}
              touch "$out"
            '';
      };
    };
}
