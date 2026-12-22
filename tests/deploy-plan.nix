{ pkgs, plan }:
let
  path = name: version: "/nix/store/00000000000000000000000000000000-nixos-system-${name}-${version}";
  host = name: {
    output = path name "26.11";
    autoDeploy = true;
  };
  targets = {
    homelab = {
      srv-one = host "srv-one";
      srv-two = host "srv-two";
    };
    vps.srv-three = host "srv-three" // {
      autoDeploy = false;
    };
  };
  history = {
    srv-one = path "srv-one" "26.11";
    srv-two = path "srv-two" "26.05";
  };
  select = group: previous: plan targets { inherit group previous; };
  lab = select "homelab" history;
  locked = select "vps" { };
  enabled = plan (targets // { vps.srv-three = host "srv-three"; }) {
    group = "vps";
    previous = { };
  };
  invalid = previous: !(builtins.tryEval (select "homelab" previous).srv-one.action).success;
in
assert
  builtins.attrNames lab == [
    "srv-one"
    "srv-two"
  ];
assert lab.srv-one.action == "skip" && lab.srv-one.reason == "unchanged";
assert lab.srv-two.action == "deploy" && lab.srv-two.reason == "changed";
assert (builtins.fromJSON (builtins.toJSON lab)).srv-two.previous == history.srv-two;
assert (select "homelab" (history // { srv-two = lab.srv-two.output; })).srv-two.action == "skip";
assert locked.srv-three.action == "skip" && locked.srv-three.reason == "disabled";
assert (select "vps" { srv-three = path "srv-three" "26.05"; }).srv-three.action == "skip";
assert enabled.srv-three.action == "deploy" && enabled.srv-three.reason == "unrecorded";
assert invalid { srv-three = path "srv-three" "26.11"; };
assert invalid { srv-two = history.srv-one; };
assert invalid { srv-two = history.srv-two + ".drv"; };
assert invalid { srv-two = null; };
assert invalid { srv-two = "untrusted"; };
assert !(builtins.tryEval (select "all" { })).success;
assert
  (plan (targets // { vps = throw "VPS evaluation leaked into homelab"; }) {
    group = "homelab";
    previous = history;
  }).srv-one.action == "skip";
pkgs.runCommand "deployment-plan" { } "touch $out"
