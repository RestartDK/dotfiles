{ config, lib, ... }:
let
  inherit (config.flake.modules.nixos) server-backup;
  inherit (config.server) geishaInventoryCheck;
  receiver = config.private.hosts.hatchi.tailnet;
  groups =
    kind:
    lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      description = "Logical ${kind} groups required in the native backup inventory.";
    };
  requiredGroups =
    pkgs: registrations: pkgs.writeText "geisha-backup-groups.json" (builtins.toJSON registrations);
in
{
  options.server.geishaInventoryCheck = lib.mkOption {
    type = lib.types.path;
    readOnly = true;
    description = "Geisha inventory validation library shared by backup and independent recovery.";
  };
  config.server.geishaInventoryCheck = ./backup/check.sh;

  config.flake.modules.nixos.srv-geisha =
    { config, pkgs, ... }:
    {
      imports = [ server-backup ];
      options.geisha.backup = {
        postgres = groups "PostgreSQL";
        redis = groups "Redis";
        files = groups "file";
      };
      config = {
        server.backup = {
          name = "geisha";
          inventoryCheck = ''
            readonly expected_receiver=${lib.escapeShellArg receiver}
            readonly required_groups=${requiredGroups pkgs config.geisha.backup}
            ${builtins.readFile geishaInventoryCheck}
          '';
        };
        systemd.services.geisha-backup = {
          requires = [
            "geisha-data.service"
            "opnix-secrets.service"
          ];
          after = [
            "srv-geisha.mount"
            "geisha-data.service"
            "opnix-secrets.service"
          ];
          bindsTo = [
            "srv-geisha.mount"
            "geisha-data.service"
          ];
        };
      };
    };

  config.perSystem =
    { pkgs, ... }:
    let
      registrations = requiredGroups pkgs {
        postgres = [
          "umami"
          "extra"
        ];
        redis = [
          "cache"
          "extra"
        ];
        files = [
          "uploads"
          "extra"
        ];
      };
    in
    {
      checks = lib.optionalAttrs pkgs.stdenv.hostPlatform.isLinux {
        srv-geisha-backup =
          pkgs.runCommand "srv-geisha-backup"
            {
              nativeBuildInputs = [ pkgs.jq ];
            }
            ''
              bash ${../../../tests/srv-geisha/backup.sh} ${../../server/backup} ${geishaInventoryCheck} ${./migration/backup.sh} ${registrations}
              touch "$out"
            '';
      };
    };
}
