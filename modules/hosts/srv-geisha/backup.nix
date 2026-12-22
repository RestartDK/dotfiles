{ config, ... }:
{
  flake.modules.nixos.srv-geisha = {
    imports = [ config.flake.modules.nixos.server-backup ];
    server.backup = {
      name = "geisha";
      inventoryCheck = ./_backup/check.sh;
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

  perSystem =
    { pkgs, lib, ... }:
    {
      checks = lib.optionalAttrs pkgs.stdenv.hostPlatform.isLinux {
        srv-geisha-backup =
          pkgs.runCommand "srv-geisha-backup"
            {
              nativeBuildInputs = import ../../server/_backup/tools.nix pkgs;
            }
            ''
              bash ${../../../tests/srv-geisha/backup.sh} ${../../server/_backup} ${./_backup/check.sh} ${./_migration/backup.sh}
              touch "$out"
            '';
      };
    };
}
