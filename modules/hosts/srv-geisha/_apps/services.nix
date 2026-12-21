{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.my.geishaApps;
  catalog = import ./catalog.nix;
  selected = lib.intersectAttrs cfg.packages catalog;
  servers = lib.filterAttrs (_: app: app ? bin) selected;
  data = import ./data.nix;
  python = import ./python-wasi.nix { inherit pkgs; };
  stateUsers = map (name: "geisha-${name}") (
    builtins.attrNames (lib.filterAttrs (_: app: app.state or false) servers)
  );
  unit =
    name: app:
    let
      id = "geisha-${name}";
      deps = map (store: "podman-geisha-${store}.service") (app.stores or [ ]);
      persistent = app.state or false;
      cwd = "/run/${id}";
      state = "${data.root}/${name}";
      isolated = app.restricted or false;
      command = "${cfg.packages.${name}}/bin/${app.bin}";
    in
    lib.nameValuePair id {
      description = "Geisha ${name}";
      wantedBy = [ "multi-user.target" ];
      wants = [ "network-online.target" ];
      after = [ "network-online.target" ] ++ deps ++ lib.optionals persistent data.units;
      bindsTo = lib.optionals persistent data.units;
      unitConfig = lib.optionalAttrs persistent (
        (data.assertions name) // { AssertPathIsDirectory = state; }
      );
      requires = deps;
      environment = {
        HOME = cwd;
        NODE_ENV = "production";
      }
      // lib.optionalAttrs (app ? port) { PORT = toString app.port; }
      // (app.environment or { });
      serviceConfig = {
        ExecStart =
          if isolated then
            "${pkgs.coreutils}/bin/env WASI_PYTHON=${python}/bin/python-wasi ${command}"
          else
            command;
        DynamicUser = !persistent;
        User = id;
        WorkingDirectory = cwd;
        RuntimeDirectory = id;
        RuntimeDirectoryMode = "0700";
        # The mount root stays private to root. Expose only this service's directory.
        BindPaths = lib.optional persistent "${state}:${cwd}";
        EnvironmentFile = lib.optional (app.envFile or true) "${cfg.runtimeDirectory}/${name}.env";
        LoadCredential = lib.optional (app.credential or false
        ) "gpc_creds.json:${cfg.runtimeDirectory}/${name}.json";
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
      // lib.optionalAttrs isolated {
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
  spa = name: ''
    root * ${cfg.packages.${name}}
    try_files {path} /index.html
    file_server
  '';
  route =
    name: app:
    let
      auth = lib.optionalString (app.restricted or false) ''
        forward_auth 127.0.0.1:${toString cfg.trustedAuthPort} {
          uri /verify
        }
      '';
      content =
        if name == "oncall-client" then
          ''
            handle_path /api/* {
              reverse_proxy 127.0.0.1:${toString catalog.oncall-server.port}
            }
            handle {
              ${spa name}
            }
          ''
        else if app ? port then
          ''
            reverse_proxy 127.0.0.1:${toString app.port}
          ''
        else
          spa name;
    in
    lib.nameValuePair "${app.host}.danielkumlin.com" {
      serverAliases = map (alias: "${alias}.danielkumlin.com") (app.aliases or [ ]);
      extraConfig = auth + content;
    };
  routed = lib.filterAttrs (
    _: app: app ? host && (!(app.restricted or false) || cfg.trustedAuthPort != null)
  ) selected;
in
{
  assertions = [
    {
      assertion = lib.all (name: cfg.packages.${name}.requiresWasiPython or false) (
        builtins.attrNames (lib.filterAttrs (_: app: app.restricted or false) servers)
      );
      message = "Bugpoint MCP and Compl.ai must use the WASI-only Python bridge, not a native interpreter.";
    }
    {
      assertion = lib.subtractLists (builtins.attrNames catalog) (builtins.attrNames cfg.packages) == [ ];
      message = "Unknown my.geishaApps.packages service. Use names from _apps/catalog.nix.";
    }
    {
      assertion = selected ? oncall-client -> selected ? oncall-server;
      message = "Oncall's client proxies /api to the oncall-server package.";
    }
  ];
  my.geishaApps.stores = lib.concatMap (app: app.stores or [ ]) (builtins.attrValues servers);
  users.groups = lib.genAttrs stateUsers (_: { });
  users.users = lib.genAttrs stateUsers (name: {
    isSystemUser = true;
    group = name;
  });
  systemd.services = lib.mapAttrs' unit servers;
  services.caddy.virtualHosts = lib.mapAttrs' route routed;
}
