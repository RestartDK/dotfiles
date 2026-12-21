{ inputs, ... }:
{
  flake.modules.nixos.srv-geisha =
    { config, lib, ... }:
    let
      cfg = config.services.onepassword-secrets;
      references = "/var/lib/geisha/opnix.json";
      required = [
        "restic-repository"
        "restic-password"
        "restic-access-key"
        "restic-secret-key"
        "backup-databases"
      ];
    in
    {
      imports = [ inputs.opnix.nixosModules.default ];
      services.onepassword-secrets = {
        enable = true;
        tokenFile = "/var/lib/opnix/token";
        configFiles = [ references ];
        outputDir = "/run/geisha-onepassword";
      };
      systemd.tmpfiles.rules = [
        "d /var/lib/geisha 0700 root root -"
        "d /var/lib/opnix 0700 root root -"
      ];
      systemd.services.opnix-secrets = {
        # Upstream treats a missing token as success. Consumers must never
        # start with missing credentials or an unprotected references file.
        preStart = ''
          test -s ${cfg.tokenFile}
          test -s ${references}
          test "$(stat -c %u:%g:%a ${references})" = 0:0:600
        '';
        postStart = lib.concatMapStringsSep "\n" (name: ''
          test -s ${cfg.outputDir}/${name}
          case "$(stat -c %u:%g:%a ${cfg.outputDir}/${name})" in
            0:0:400|0:0:600) ;;
            *) exit 1 ;;
          esac
        '') required;
        serviceConfig = {
          UMask = "0077";
          StandardOutput = "null";
          StandardError = "null";
          PrivateTmp = true;
          ProtectHome = true;
          NoNewPrivileges = true;
        };
      };
    };
}
