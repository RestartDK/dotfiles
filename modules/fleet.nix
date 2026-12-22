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
  # CI still evaluates every non-VPS Linux host, independent of remote command access.
  linuxHosts = removeAttrs config.flake.nixosConfigurations (builtins.attrNames config.vps);
  managed = builtins.attrValues linuxHosts ++ builtins.attrValues config.flake.darwinConfigurations;
  members = lib.concatMap (
    host:
    let
      inherit (host.config.my.host) fleet;
    in
    lib.optional fleet.enable fleet.alias
  ) managed;
  isolatedHosts = lib.concatLists (
    lib.mapAttrsToList (name: spec: [
      name
      spec.alias
    ]) config.vps
  );
  fleetInventory = {
    schemaVersion = 1;
    inherit isolatedHosts;
    hosts =
      assert lib.assertMsg (
        builtins.length members == builtins.length (lib.unique members)
      ) "Fleet members must have distinct SSH aliases";
      map (
        name:
        assert lib.assertMsg (!(builtins.elem name isolatedHosts)) "VPS aliases cannot be fleet targets";
        assert lib.assertMsg (
          (sshSettings.${name} or { }) ? User
        ) "Fleet members require an SSH alias with a user";
        {
          inherit name;
        }
      ) (lib.sort builtins.lessThan members);
  };
in
{
  flake = {
    inherit fleetInventory;
    fleetSystems = builtins.mapAttrs (_: host: host.config.system.build.toplevel.drvPath) linuxHosts;

    modules.generic.fleet-options =
      { config, lib, ... }:
      {
        options.my.host.fleet = {
          enable = lib.mkEnableOption "remote commands from the fleet CLI";
          alias = lib.mkOption {
            type = lib.types.strMatching "[a-zA-Z0-9][a-zA-Z0-9._-]*";
            default = config.networking.hostName;
            defaultText = lib.literalExpression "config.networking.hostName";
            description = "SSH alias used to reach this fleet member.";
          };
        };
      };

    modules.nixos.host-options.imports = [ config.flake.modules.generic.fleet-options ];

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
                all(.hosts[].name; type == "string" and length > 0 and
                  . != "local" and . != "all" and . != "available")
              ' <<< ${lib.escapeShellArg (builtins.toJSON fleetInventory)} >/dev/null
              touch $out
            '';
      };
    };
}
