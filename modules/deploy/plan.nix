{
  config,
  lib,
  self,
  ...
}:
let
  target = name: autoDeploy: {
    inherit autoDeploy;
    output = self.nixosConfigurations.${name}.config.system.build.toplevel.outPath;
  };
  deploymentTargets = {
    homelab = lib.mapAttrs (name: _: target name true) self.deploy.nodes;
    vps = lib.mapAttrs (name: spec: target name spec.autoDeploy) config.vps;
  };
  plan = import ./_plan.nix lib;
in
{
  flake = {
    inherit deploymentTargets;
    deploymentPlan = plan deploymentTargets;
  };
  perSystem = { pkgs, system, ... }: {
    checks = lib.optionalAttrs (system == "x86_64-linux") {
      deployment-plan = import ../../tests/deploy-plan.nix { inherit pkgs plan; };
    };
  };
}
