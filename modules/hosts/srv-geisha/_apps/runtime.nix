{ lib, pkgs }:
let
  data = import ./data.nix;
  python = import ./python-wasi.nix { inherit pkgs; };
in
{
  service = name: command: {
    description = "Geisha ${name}";
    wantedBy = [ "multi-user.target" ];
    wants = [ "network-online.target" ];
    after = [ "network-online.target" ];
    environment = {
      HOME = "/run/geisha-${name}";
      NODE_ENV = "production";
    };
    serviceConfig = {
      ExecStart = command;
      User = "geisha-${name}";
      DynamicUser = lib.mkDefault true;
      WorkingDirectory = "/run/geisha-${name}";
      RuntimeDirectory = "geisha-${name}";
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

  envFile =
    name:
    data.secrets
    // {
      serviceConfig.EnvironmentFile = "${data.runtime}/${name}.env";
    };
  depends = units: {
    after = units;
    bindsTo = units;
  };

  # A stable UID owns restored files. Only its working directory is writable.
  persistent =
    name:
    let
      id = "geisha-${name}";
    in
    {
      geisha.backup.files = [ name ];
      users.groups.${id} = { };
      users.users.${id} = {
        isSystemUser = true;
        group = id;
      };
      systemd.services.${id} = lib.mkMerge [
        (data.restored name)
        {
          unitConfig.AssertPathIsDirectory = "${data.root}/${name}";
          serviceConfig = {
            DynamicUser = false;
            BindPaths = [ "${data.root}/${name}:/run/${id}" ];
          };
        }
      ];
    };

  # Set the interpreter after reading EnvironmentFile so it cannot be overridden there.
  restricted =
    package: bin:
    assert lib.assertMsg (package.requiresWasiPython or false
    ) "Generated Python requires a WASI-only application package";
    "${pkgs.coreutils}/bin/env WASI_PYTHON=${python}/bin/python-wasi ${package}/bin/${bin}";
  sandbox.serviceConfig = {
    InaccessiblePaths = [
      "-/run/docker.sock"
      "-/run/podman"
    ];
    MemoryMax = "1G";
    TasksMax = 64;
    CPUQuota = "200%";
    LimitCORE = 0;
  };
  forwardAuth = port: ''
    forward_auth 127.0.0.1:${toString port} {
      uri /verify
    }
  '';
  spa = package: ''
    root * ${package}
    try_files {path} /index.html
    file_server
  '';
}
