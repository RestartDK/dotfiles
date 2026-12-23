{
  flake.modules.nixos.geisha-unit-policy =
    { config, lib, ... }:
    let
      inherit (lib) mkOption types;
      policy = types.submodule {
        options = {
          restored = mkOption {
            type = types.nullOr types.nonEmptyStr;
            default = null;
            description = "Restore marker required before starting this service.";
          };
          secrets = lib.mkEnableOption "waiting for the OpNix credentials";
          dependsOn = mkOption {
            type = types.listOf types.str;
            default = [ ];
            description = "Units that must start before and remain active with this service.";
          };
        };
      };
      service =
        _: cfg:
        let
          restored = cfg.restored != null;
          dependencies =
            cfg.dependsOn
            ++ lib.optionals restored [
              "srv-geisha.mount"
              "geisha-data.service"
            ];
          secrets = lib.optional cfg.secrets "opnix-secrets.service";
        in
        {
          after = dependencies ++ secrets;
          bindsTo = dependencies;
          requires = secrets;
          # Assertions (not Conditions): a failed restore must also stop dependent writers.
          unitConfig = lib.mkIf restored {
            AssertFileNotEmpty = [ "/var/lib/geisha/restored/${cfg.restored}" ];
            AssertPathIsMountPoint = "/srv/geisha";
            AssertPathIsReadWrite = "/srv/geisha";
          };
        };
    in
    {
      options.geisha = {
        unitPolicy = mkOption {
          type = types.attrsOf policy;
          default = { };
          description = "Storage and credential prerequisites by systemd service name.";
        };
        dataRoot = mkOption {
          type = types.str;
          readOnly = true;
          default = "/srv/geisha/apps";
        };
        secretRoot = mkOption {
          type = types.str;
          readOnly = true;
          default = "/run/geisha-onepassword";
        };
      };
      config.systemd.services = lib.mapAttrs service config.geisha.unitPolicy;
    };
}
