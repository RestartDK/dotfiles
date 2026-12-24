{
  flake.modules.nixos.geisha-wasi =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      workers = config.geisha.wasiWorkers;
      socket = user: "/run/${user}-wasi.sock";
      byWorker =
        suffix: f:
        lib.mapAttrs' (user: runner: lib.nameValuePair "${user}-wasi${suffix}" (f user runner)) workers;
    in
    {
      options.geisha = {
        wasiWorkers = lib.mkOption {
          type = lib.types.attrsOf lib.types.package;
          default = { };
          description = "Fixed guest interpreter per application user.";
        };
        wasiClients = lib.mkOption {
          type = lib.types.attrsOf lib.types.path;
          readOnly = true;
          description = "Socket clients preserving the interpreter's arguments, streams and exit status.";
        };
      };

      config = {
        # s6 passes the three standard descriptors, not the application environment.
        # The server always prepends its own executable; clients cannot select it.
        geisha.wasiClients = lib.mapAttrs (
          user: _:
          pkgs.writeShellScript "${user}-wasi" ''
            export PATH=${pkgs.s6}/bin
            exec ${pkgs.s6}/bin/s6-sudo -e -t 3000 -T 9000 ${socket user} "$@"
          ''
        ) workers;

        systemd.sockets = byWorker "" (
          user: _: {
            socketConfig = {
              ListenStream = socket user;
              SocketUser = user;
              SocketMode = "0600";
              Accept = true;
              MaxConnections = 2;
              RemoveOnStop = true;
            };
          }
        );
        systemd.services = byWorker "@" (
          _: runner: {
            serviceConfig = {
              ExecStart = "${pkgs.s6}/bin/s6-sudod -t 2000 ${lib.getExe runner}";
              StandardInput = "socket";
              StandardOutput = "socket";
              StandardError = "journal";
              DynamicUser = true;
              NoNewPrivileges = true;
              CapabilityBoundingSet = "";
              PrivateNetwork = true;
              RestrictAddressFamilies = [ "AF_UNIX" ];
              # libc probes local name-service sockets at startup. Deny without SIGSYS.
              SystemCallFilter = [ "~connect:EPERM" ];
              PrivatePIDs = true;
              ProtectProc = "invisible";
              PrivateDevices = true;
              PrivateTmp = true;
              ProtectSystem = "strict";
              ProtectHome = true;
              InaccessiblePaths = [
                "/run"
                "/srv"
                "/var/lib"
              ];
              ProtectKernelTunables = true;
              ProtectKernelModules = true;
              ProtectControlGroups = true;
              RestrictNamespaces = true;
              RestrictSUIDSGID = true;
              UMask = "0077";
              LimitCORE = 0;
              TasksMax = 32;
              MemoryMax = "256M";
              CPUQuota = "100%";
              RuntimeMaxSec = 8;
              TimeoutStopSec = 1;
            };
          }
        );
      };
    };
}
