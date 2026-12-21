{
  config,
  inputs,
  self,
  lib,
  ...
}:
let
  host = self.nixosConfigurations.srv-geisha;
  deployLib = inputs.deploy-rs.lib.x86_64-linux;
  native = deployLib.activate.nixos host;
  guard = builtins.readFile ./_deploy/guard.sh;
  activate = ''
    ${guard}
    ${native}/deploy-rs-activate
    for unit in caddy sshd tailscaled geisha-data opnix-secrets; do
      systemctl is-active --quiet "$unit.service" || exit 1
    done
  '';
  pin = host.pkgs.writeText "geisha-known-hosts" ''
    srv-geisha ${config.private.hosts.geisha.sshHostKey}
  '';
in
{
  flake.geishaDeploy = {
    autoRollback = true;
    magicRollback = true;
    sshOpts = [
      "-oBatchMode=yes"
      "-oStrictHostKeyChecking=yes"
      "-oHostKeyAlias=srv-geisha"
      "-oUserKnownHostsFile=${pin}"
      "-oGlobalKnownHostsFile=/dev/null"
      "-oUpdateHostKeys=no"
      "-oControlPath=none"
      "-oConnectTimeout=15"
    ];
    nodes.srv-geisha = {
      hostname = "srv-geisha";
      sshUser = host.config.my.host.userName;
      interactiveSudo = false;
      profiles.system = {
        user = "root";
        path =
          (
            deployLib.activate.custom
            // {
              dryActivate = activate;
              test = activate;
              boot = activate;
            }
          )
            host.config.system.build.toplevel
            activate;
      };
    };
  };
  perSystem =
    { system, ... }:
    lib.optionalAttrs (system == "x86_64-linux") {
      packages.geisha-known-hosts = pin;
      checks = lib.mapAttrs' (name: check: lib.nameValuePair "srv-geisha-${name}" check) (
        deployLib.deployChecks self.geishaDeploy
      );
    };
}
