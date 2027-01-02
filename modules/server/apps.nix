{
  flake.modules.nixos.native-apps =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      inherit (lib) mkOption types;
      inherit (config.server) apps appUnitPrefix;
      files = types.attrsOf (types.strMatching "/[^[:space:]:]+");
      app = types.submodule (
        { name, ... }: {
          options = {
            package = mkOption { type = types.package; };
            executable = mkOption {
              type = types.nonEmptyStr;
              default = name;
            };
            environment = mkOption {
              type = types.attrsOf types.str;
              default = { };
            };
            secretEnvironment = mkOption {
              type = files;
              default = { };
              description = "Credential files keyed by the environment variables required by the process.";
            };
            credentials = mkOption {
              type = files;
              default = { };
              description = "Files keyed by the filename in the service credential directory.";
            };
            healthUrl = mkOption {
              type = types.nullOr types.nonEmptyStr;
              default = null;
            };
            commandPrefix = mkOption {
              type = types.str;
              default = "";
              internal = true;
            };
          };
        }
      );
      service =
        name: cfg:
        let
          id = "${appUnitPrefix}${name}";
          command = "${cfg.commandPrefix}${cfg.package}/bin/${cfg.executable}";
          wrapper = pkgs.writeShellScript "${id}-environment" ''
            set -eu
            ${lib.concatMapStringsSep "\n" (
              key:
              assert builtins.match "[A-Z_][A-Z0-9_]*" key != null;
              assert
                !(cfg.environment ? ${key})
                && !(builtins.elem key [
                  "HOME"
                  "NODE_ENV"
                  "WASI_PYTHON"
                  "CREDENTIALS_DIRECTORY"
                ]);
              ''
                file="$CREDENTIALS_DIRECTORY/env-${key}"
                test -s "$file" && test -r "$file" || exit 1
                if IFS= read -r -d "" ${key} < "$file"; then exit 1; fi
                export ${key}
              ''
            ) (builtins.attrNames cfg.secretEnvironment)}
            exec "$@"
          '';
        in
        lib.nameValuePair id {
          description = "Application ${name}";
          wantedBy = [ "multi-user.target" ];
          wants = [ "network-online.target" ];
          after = [ "network-online.target" ];
          environment = cfg.environment // {
            HOME = "/run/${id}";
            NODE_ENV = "production";
          };
          serviceConfig = {
            ExecStart = lib.optionalString (cfg.secretEnvironment != { }) "${wrapper} " + command;
            User = id;
            DynamicUser = lib.mkDefault true;
            LoadCredential =
              lib.mapAttrsToList (key: file: "${key}:${file}") cfg.credentials
              ++ lib.mapAttrsToList (key: file: "env-${key}:${file}") cfg.secretEnvironment;
            WorkingDirectory = "/run/${id}";
            RuntimeDirectory = id;
            RuntimeDirectoryMode = "0700";
            Restart = "on-failure";
            RestartSec = 5;
            TimeoutStopSec = 90;
            UMask = "0077";
            NoNewPrivileges = true;
            PrivateTmp = true;
            PrivateDevices = true;
            ProtectHome = true;
            ProtectSystem = "strict";
            ProtectProc = "invisible";
            ProtectKernelTunables = true;
            ProtectKernelModules = true;
            ProtectControlGroups = true;
            RestrictSUIDSGID = true;
            RestrictNamespaces = true;
            RestrictAddressFamilies = [
              "AF_UNIX"
              "AF_INET"
              "AF_INET6"
            ];
            CapabilityBoundingSet = "";
          };
        };
    in
    {
      options.server = {
        appUnitPrefix = mkOption {
          type = types.str;
          default = "";
        };
        apps = mkOption {
          type = types.attrsOf app;
          default = { };
          description = "Native application processes keyed by service suffix.";
        };
      };
      config.systemd.services = lib.mapAttrs' service apps;
    };
}
