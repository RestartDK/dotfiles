{
  inputs,
  lib,
  self,
  ...
}:
let
  deployLib = inputs.deploy-rs.lib.x86_64-linux;

  # Every node activates the same way: as root, through the deployment account,
  # and only on the machine whose hostname matches.
  node =
    name:
    let
      nixos = self.nixosConfigurations.${name};
    in
    {
      hostname = nixos.config.networking.hostName;
      sshUser = nixos.config.my.deploy.userName;
      interactiveSudo = false;
      profiles.system = {
        user = "root";
        path =
          let
            native = deployLib.activate.nixos nixos;
            activate = ''
              if [[ "$(< /etc/hostname)" != ${name} ]]; then
                echo "${name} hostname mismatch; activation denied" >&2
                exit 1
              fi
              exec ${native}/deploy-rs-activate
            '';
          in
          (
            deployLib.activate.custom
            // {
              dryActivate = activate;
              boot = activate;
              test = activate;
            }
          )
            nixos.config.system.build.toplevel
            activate;
      };
    };
in
{
  flake.deploy = {
    autoRollback = true;
    magicRollback = true;
    sshOpts = [
      "-o"
      "StrictHostKeyChecking=yes"
      "-o"
      "ConnectTimeout=15"
      "-o"
      "ServerAliveInterval=15"
      "-o"
      "ServerAliveCountMax=3"
    ];
    nodes = lib.genAttrs [
      "srv-nana"
      "srv-hatchi"
    ] node;
  };

  perSystem =
    { system, ... }:
    {
      checks = lib.optionalAttrs (system == "x86_64-linux") (
        lib.concatMapAttrs (
          nodeName: node:
          lib.mapAttrs' (checkName: check: lib.nameValuePair "${nodeName}-${checkName}" check) (
            deployLib.deployChecks (self.deploy // { nodes.${nodeName} = node; })
          )
        ) self.deploy.nodes
      );
    };
}
