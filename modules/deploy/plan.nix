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
  plan =
    targets:
    { group, previous }:
    let
      hosts = targets.${group};
      valid =
        name: path:
        builtins.isString path
        &&
          builtins.match "/nix/store/[0123456789abcdfghijklmnpqrsvwxyz]{32}-nixos-system-${name}-[0-9][a-zA-Z0-9._+-]*" path
          != null
        && builtins.match ".*\\.drv" path == null;
      changed = lib.filterAttrs (
        name: host: host.autoDeploy && (previous.${name} or null) != host.output
      ) hosts;
    in
    assert targets ? ${group};
    assert builtins.isAttrs previous;
    assert builtins.all (name: hosts ? ${name} && valid name previous.${name}) (
      builtins.attrNames previous
    );
    {
      selected = builtins.mapAttrs (
        name: host:
        assert valid name host.output;
        host.output
      ) changed;
      reasons = builtins.mapAttrs (
        name: host:
        if !host.autoDeploy then
          "disabled"
        else if !(changed ? ${name}) then
          "unchanged"
        else if previous ? ${name} then
          "changed"
        else
          "unrecorded"
      ) hosts;
    };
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
