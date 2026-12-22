targets:
{ group, previous }:
let
  hosts = targets.${group} or (throw "Unknown deployment group");
  valid =
    name: path:
    builtins.isString path
    &&
      builtins.match "/nix/store/[0123456789abcdfghijklmnpqrsvwxyz]{32}-nixos-system-${name}-[0-9][a-zA-Z0-9._+-]*" path
      != null
    && builtins.match ".*\\.drv" path == null;
  decide =
    name: target:
    let
      inherit (target) output autoDeploy;
      last = previous.${name} or null;
      reason =
        if !autoDeploy then
          "disabled"
        else if last == null then
          "unrecorded"
        else if last == output then
          "unchanged"
        else
          "changed";
    in
    assert valid name output;
    {
      inherit output autoDeploy reason;
      previous = last;
      action = if autoDeploy && last != output then "deploy" else "skip";
    };
in
assert builtins.isAttrs previous;
assert builtins.all (name: hosts ? ${name} && valid name previous.${name}) (
  builtins.attrNames previous
);
builtins.mapAttrs decide hosts
