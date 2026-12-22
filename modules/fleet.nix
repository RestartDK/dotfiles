{
  config,
  inputs,
  lib,
  withSystem,
  ...
}:
let
  sshSettings =
    (config.flake.modules.homeManager.ssh {
      inherit (inputs.home-manager) lib;
      pkgs = withSystem "x86_64-linux" ({ pkgs, ... }: pkgs);
      network = config.private;
    }).programs.ssh.settings;
  members = [
    "dkumlin-framework"
    "hatchi"
    "nana"
    "titan"
    "titan-2"
  ];
  isolatedHosts = lib.concatLists (
    lib.mapAttrsToList (name: spec: [
      name
      spec.alias
    ]) config.vps
  );
  fleetInventory = {
    schemaVersion = 1;
    inherit isolatedHosts;
    hosts = map (
      name:
      assert sshSettings.${name} ? User;
      assert !builtins.elem name isolatedHosts;
      {
        inherit name;
      }
    ) members;
  };
in
{
  flake = {
    inherit fleetInventory;
    fleetSystems = builtins.mapAttrs (_: host: host.config.system.build.toplevel.drvPath) (
      removeAttrs config.flake.nixosConfigurations (builtins.attrNames config.vps)
    );

    modules.homeManager.fleet =
      { config, ... }:
      {
        home.packages = [ config.my.packages.fleet ];
      };
  };

  perSystem =
    { config, pkgs, ... }:
    {
      packages.fleet = pkgs.writeShellApplication {
        name = "fleet";
        runtimeInputs = [
          pkgs.coreutils
          pkgs.hostname
          pkgs.jq
          pkgs.nix
          pkgs.openssh
        ];
        text = builtins.readFile ../bin/fleet;
      };

      apps.fleet = {
        type = "app";
        program = "${config.packages.fleet}/bin/fleet";
      };

      checks = {
        fleet =
          pkgs.runCommand "fleet-tests"
            {
              nativeBuildInputs = [
                pkgs.bash
                pkgs.coreutils
                pkgs.jq
              ];
            }
            ''
              FLEET_BIN=${../bin/fleet} FLEET_TEST_BASH=${pkgs.bash}/bin/bash bash ${../tests/fleet.sh}
              touch $out
            '';
        fleet-inventory =
          pkgs.runCommand "fleet-inventory-check"
            {
              nativeBuildInputs = [ pkgs.jq ];
            }
            ''
              jq -e '
                .schemaVersion == 1 and
                (.hosts | type == "array" and length > 0) and
                all(.hosts[]; (.name | type == "string") and (.name | length > 0))
              ' <<< ${lib.escapeShellArg (builtins.toJSON fleetInventory)} >/dev/null
              touch $out
            '';
      };
    };
}
