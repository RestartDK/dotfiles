{ config, self, ... }:
let
  inherit (config.flake.modules) nixos;
  pythonWasi = self.packages.x86_64-linux.python-wasi;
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
      inherit (lib) mkOption types;
      inherit (config.geisha)
        apps
        dataRoot
        secretRoot
        wasiClients
        ;
      app = types.submodule (
        { name, ... }:
        {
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
            envFile = lib.mkEnableOption "loading the application's OpNix environment file";
            credentials = mkOption {
              type = types.attrsOf types.nonEmptyStr;
              default = { };
              description = "OpNix file names keyed by the credential name within the service.";
            };
            dependsOn = mkOption {
              type = types.listOf types.str;
              default = [ ];
            };
            persistent = lib.mkEnableOption "a restored working directory with a stable owner";
            wasi = lib.mkEnableOption "the restricted WASI interpreter for generated Python";
            healthUrl = mkOption {
              type = types.nullOr types.nonEmptyStr;
              default = null;
            };
          };
        }
      );
      persistent = lib.filterAttrs (_: cfg: cfg.persistent) apps;
      byUnit = f: lib.mapAttrs' (name: cfg: lib.nameValuePair "geisha-${name}" (f name cfg));
      service =
        name: cfg:
        let
          id = "geisha-${name}";
          command = "${cfg.package}/bin/${cfg.executable}";
          # Set the interpreter after reading EnvironmentFile so it cannot be overridden there.
          restricted =
            assert lib.assertMsg (cfg.package.requiresWasiPython or false
            ) "Generated Python requires a WASI-only application package";
            "${pkgs.coreutils}/bin/env WASI_PYTHON=${wasiClients.${id}} ${command}";
        in
        {
          description = "Geisha ${name}";
          wantedBy = [ "multi-user.target" ];
          wants = [ "network-online.target" ];
          after = [ "network-online.target" ];
          environment = cfg.environment // {
            HOME = "/run/${id}";
            NODE_ENV = "production";
          };
          unitConfig.AssertPathIsDirectory = lib.mkIf cfg.persistent "${dataRoot}/${name}";
          serviceConfig = {
            ExecStart = if cfg.wasi then restricted else command;
            User = id;
            DynamicUser = if cfg.persistent then false else lib.mkDefault true;
            BindPaths = lib.mkIf cfg.persistent [ "${dataRoot}/${name}:/run/${id}" ];
            EnvironmentFile = lib.mkIf cfg.envFile "${secretRoot}/${name}.env";
            LoadCredential = lib.mkIf (cfg.credentials != { }) (
              lib.mapAttrsToList (key: file: "${key}:${secretRoot}/${file}") cfg.credentials
            );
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
          }
          // lib.optionalAttrs cfg.wasi {
            InaccessiblePaths = [
              "-/run/docker.sock"
              "-/run/podman"
            ];
            MemoryMax = "1G";
            TasksMax = 64;
            CPUQuota = "200%";
            LimitCORE = 0;
          };
        };
    in
    {
      imports = [ nixos.geisha-wasi ];
      options.geisha.apps = mkOption {
        type = types.attrsOf app;
        default = { };
        description = "Native Geisha application processes keyed by service suffix.";
      };
      config = {
        systemd.services = byUnit service apps;
        geisha.wasiWorkers = byUnit (
          _: cfg:
          pythonWasi.override {
            guestModules = cfg.package.wasiModules or null;
          }
        ) (lib.filterAttrs (_: cfg: cfg.wasi) apps);
        geisha.unitPolicy = byUnit (name: cfg: {
          dependsOn = cfg.dependsOn ++ lib.optional cfg.wasi "geisha-${name}-wasi.socket";
          secrets = cfg.envFile || cfg.credentials != { };
          restored = lib.mkIf cfg.persistent name;
        }) apps;
        # A stable UID owns restored files. Only its working directory is writable.
        users.groups = byUnit (_: _: { }) persistent;
        users.users = byUnit (name: _: {
          isSystemUser = true;
          group = "geisha-${name}";
        }) persistent;
        geisha.backup.files = builtins.attrNames persistent;
        server.monitoring = {
          units = lib.mapAttrsToList (name: _: "geisha-${name}.service") apps;
          http = lib.mapAttrs (_: cfg: cfg.healthUrl) (lib.filterAttrs (_: cfg: cfg.healthUrl != null) apps);
        };
      };
    };
}
