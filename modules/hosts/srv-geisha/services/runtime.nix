{ config, self, ... }:
let
  inherit (config.flake.modules) nixos;
  pythonWasi = self.packages.x86_64-linux.python-wasi;
  prefix = "geisha-";
in
{
  flake.modules.nixos.srv-geisha =
    { config, lib, ... }:
    let
      inherit (config.server) apps;
    in
    {
      imports = [ nixos.geisha-runtime ];
      geisha.backup.files = builtins.attrNames (lib.filterAttrs (_: cfg: cfg.persistent) apps);
      server.monitoring = {
        units = lib.mapAttrsToList (name: _: "${prefix}${name}.service") apps;
        http = lib.mapAttrs (_: cfg: cfg.healthUrl) (lib.filterAttrs (_: cfg: cfg.healthUrl != null) apps);
      };
    };

  flake.modules.nixos.geisha-runtime =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      inherit (lib) mkOption types;
      inherit (config.server) apps;
      inherit (config.geisha) dataRoot wasiClients;
      persistent = lib.filterAttrs (_: cfg: cfg.persistent) apps;
      byUnit = f: lib.mapAttrs' (name: cfg: lib.nameValuePair "${prefix}${name}" (f name cfg));
      deployment = types.submodule (
        { config, name, ... }: {
          options = {
            dependsOn = mkOption {
              type = types.listOf types.str;
              default = [ ];
            };
            persistent = lib.mkEnableOption "a restored working directory with a stable owner";
            wasi = lib.mkEnableOption "the restricted WASI interpreter for generated Python";
          };
          config.commandPrefix = lib.mkIf config.wasi (
            assert lib.assertMsg (config.package.requiresWasiPython or false
            ) "Generated Python requires a WASI-only application package";
            "${pkgs.coreutils}/bin/env WASI_PYTHON=${wasiClients."${prefix}${name}"} "
          );
        }
      );
    in
    {
      imports = [
        nixos.native-apps
        nixos.geisha-unit-policy
        nixos.geisha-wasi
      ];
      options.server.apps = mkOption { type = types.attrsOf deployment; };
      config = {
        server.appUnitPrefix = prefix;
        assertions = lib.mapAttrsToList (name: cfg: {
          assertion = lib.all (lib.hasPrefix "/run/secrets/") (
            builtins.attrValues cfg.credentials ++ builtins.attrValues cfg.secretEnvironment
          );
          message = "Geisha ${name} requires runtime SOPS credentials";
        }) apps;
        systemd.services = byUnit (name: cfg: {
          unitConfig.AssertPathIsDirectory = lib.mkIf cfg.persistent "${dataRoot}/${name}";
          serviceConfig = lib.mkMerge [
            (lib.mkIf cfg.persistent {
              DynamicUser = false;
              BindPaths = [ "${dataRoot}/${name}:/run/${prefix}${name}" ];
            })
            (lib.mkIf cfg.wasi {
              InaccessiblePaths = [
                "-/run/docker.sock"
                "-/run/podman"
              ];
              MemoryMax = "1G";
              TasksMax = 64;
              CPUQuota = "200%";
              LimitCORE = 0;
            })
          ];
        }) apps;
        geisha.wasiWorkers = byUnit (
          _: cfg:
          pythonWasi.override {
            guestModules = cfg.package.wasiModules or null;
          }
        ) (lib.filterAttrs (_: cfg: cfg.wasi) apps);
        geisha.unitPolicy = byUnit (name: cfg: {
          dependsOn = cfg.dependsOn ++ lib.optional cfg.wasi "${prefix}${name}-wasi.socket";
          secrets = cfg.secretEnvironment != { } || cfg.credentials != { };
          restored = lib.mkIf cfg.persistent name;
        }) apps;
        users.groups = byUnit (_: _: { }) persistent;
        users.users = byUnit (name: _: {
          isSystemUser = true;
          group = "${prefix}${name}";
        }) persistent;
      };
    };
}
