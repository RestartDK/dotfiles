{
  config,
  inputs,
  lib,
  partitionStack,
  ...
}:
let
  personal = config.partitions.personal.module;
in
{
  imports = [ inputs.flake-parts.flakeModules.partitions ];

  partitions.personal.extraInputsFlake = ../../inputs/personal;
  partitionedAttrs = {
    nixosConfigurations = "personal";
    darwinConfigurations = "personal";
    nixosModules = "personal";
    deploy = "personal";
    vpsDeploy = "personal";
    deploymentTargets = "personal";
    deploymentPlan = "personal";
    fleetInventory = "personal";
    fleetSystems = "personal";
    checks = "personal";
    formatter = "personal";
  };

  # Forward only the machine-specific leaves of shared outputs. Forwarding all
  # of modules or devShells would make even the editor load the personal lock.
  flake.modules = lib.optionalAttrs (partitionStack == [ ]) {
    nixos = lib.mkForce personal.flake.modules.nixos;
    darwin = lib.mkForce personal.flake.modules.darwin;
    generic = lib.mkForce personal.flake.modules.generic;
    homeManager = lib.genAttrs [
      "dkumlin-twin-macbook-pro"
      "hex"
      "karabiner"
      "rex"
    ] (name: lib.mkForce personal.flake.modules.homeManager.${name});
  };
  perSystem =
    { system, ... }:
    lib.optionalAttrs (partitionStack == [ ]) {
      devShells.default = lib.mkForce personal.flake.devShells.${system}.default;
    };
}
