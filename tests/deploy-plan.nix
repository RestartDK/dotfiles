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
  invalid = previous: !(builtins.tryEval (select "homelab" previous)).success;
in
assert lab.selected == { srv-two = targets.homelab.srv-two.output; };
assert
  lab.reasons == {
    srv-one = "unchanged";
    srv-two = "changed";
  };
assert (select "homelab" (history // lab.selected)).selected == { };
assert (select "homelab" { }).selected == builtins.mapAttrs (_: h: h.output) targets.homelab;
assert locked.selected == { } && locked.reasons.srv-three == "disabled";
assert (select "vps" { srv-three = path "srv-three" "26.05"; }).selected == { };
assert
  enabled.selected.srv-three == (host "srv-three").output
  && enabled.reasons.srv-three == "unrecorded";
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
  }).selected == lab.selected;
assert
  (plan
    {
      vps.srv-three = {
        autoDeploy = false;
        output = throw "disabled host evaluated";
      };
    }
    {
      group = "vps";
      previous = { };
    }
  ).selected == { };
pkgs.runCommand "deployment-plan" { } "touch $out"
