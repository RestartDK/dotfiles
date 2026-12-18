let
  cacheDir = "/var/lib/nix-cache";
  keyFile = "${cacheDir}/secret";
  trustedKey = "hatchi-cache-1:LrCQUUSFDL/+vRytC8mskDaygp91ALVrqAZ8jPwweJI=";

  installer =
    pkgs: destination: pin:
    pkgs.writeShellApplication {
      name = "install-hatchi-cache-key";
      runtimeInputs = [
        pkgs.coreutils
        pkgs.diffutils
        pkgs.openssl
      ];
      text = ''
        dest=${pkgs.lib.escapeShellArg destination}
        pin=${pkgs.lib.escapeShellArg pin}
      ''
      + builtins.readFile ./cache-key.sh;
    };
in
{
  flake.modules.nixos.srv-hatchi-cache =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      provisioned = config.my.hatchi.infrastructure != null;
    in
    {
      options.my.hatchi.installCacheKey = lib.mkOption {
        type = lib.types.package;
        readOnly = true;
        default = installer pkgs keyFile trustedKey;
        description = "Validate or atomically install Hatchi's Nix signing key.";
      };

      config = {
        nix.settings.secret-key-files = [ keyFile ];
        systemd.tmpfiles.rules = [ "d ${cacheDir} 0700 root root -" ];

        services.harmonia.cache = {
          enable = true;
          signKeyPaths = [ keyFile ];
        };

        # Harmonia is socket-activated. Don't accept requests without a key.
        # A successful refresh starts the service (and its required socket)
        # even if the first fetch failed. A cached key still works offline.
        systemd.sockets.harmonia = lib.mkIf provisioned {
          unitConfig.ConditionFileNotEmpty = keyFile;
        };
        systemd.services = lib.mkIf provisioned {
          harmonia.after = [ "hatchi-credentials.service" ];
          hatchi-credentials.onSuccess = [ "harmonia.service" ];
        };

        services.caddy.virtualHosts."cache.${config.my.domain}".extraConfig =
          "reverse_proxy localhost:5000";
      };
    };

  perSystem =
    { pkgs, ... }:
    let
      fixture = "fixture-1:O2onvM62pC1io6jQKm8Nc2UyFXcd4kOmOsBIoYtZ2ik=";
    in
    {
      checks.srv-hatchi-cache-key =
        pkgs.runCommand "srv-hatchi-cache-key"
          {
            nativeBuildInputs = [
              pkgs.bash
              pkgs.coreutils
              pkgs.gnugrep
              (installer pkgs "cache/secret" fixture)
            ];
          }
          ''
            bash ${../../../tests/srv-hatchi/cache-key.sh} ${fixture}
            touch "$out"
          '';
    };
}
