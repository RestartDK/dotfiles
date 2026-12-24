{
  config,
  inputs,
  lib,
  self,
  ...
}:
let
  inherit (lib)
    mapAttrs
    mapAttrs'
    nameValuePair
    types
    ;
  deployLib = inputs.deploy-rs.lib.x86_64-linux;
  hosts = mapAttrs (
    name: spec:
    let
      host = self.nixosConfigurations.${name};
      inherit (host) pkgs;
      inherit (host.config.my.host) userName;
      inherit (config.private.hosts.${spec.alias}) sshHostKey tailnet;
      pin = pkgs.writeText "${name}-known-hosts" "${name} ${sshHostKey}\n";
      sshOpts = [
        "-oBatchMode=yes"
        "-oStrictHostKeyChecking=yes"
        "-oHostKeyAlias=${name}"
        "-oHostName=${tailnet}"
        "-oUserKnownHostsFile=${pin}"
        "-oGlobalKnownHostsFile=/dev/null"
        "-oUpdateHostKeys=no"
        "-oControlPath=none"
        "-oConnectTimeout=15"
      ];
      guard = ''
        set -euo pipefail
        marker=${lib.escapeShellArg spec.unlockFile}
        [[ $(</etc/hostname) == ${lib.escapeShellArg name} && -x /run/current-system/bin/switch-to-configuration ]]
        [[ -f $marker && ! -L $marker && $(stat -c %u:%g:%a "$marker") == 0:0:600 ]]
        [[ $(<"$marker") == ${lib.escapeShellArg name} ]]
        ${spec.preflight}
      '';
      native = deployLib.activate.nixos host;
      activate = ''
        ${guard}
        ${native}/deploy-rs-activate
        test "$(readlink -f /run/current-system)" = ${host.config.system.build.toplevel}
        for unit in ${lib.escapeShellArgs spec.requiredUnits}; do
          systemctl is-active --quiet -- "$unit"
        done
      '';
    in
    assert host.config.networking.hostName == name;
    assert !(self.deploy.nodes ? ${name});
    {
      inherit pin;
      preflight = pkgs.writeShellApplication {
        name = "${name}-preflight";
        runtimeInputs = [ pkgs.openssh ];
        text = ''
          user=${lib.escapeShellArg userName}
          if (( $# )); then
            ${
              if spec.autoDeploy then
                ''
                  [[ $# == 1 && $1 == --automatic ]]
                  user=${lib.escapeShellArg host.config.my.deploy.userName}
                ''
              else
                "exit 2"
            }
          fi
          exec ssh ${lib.escapeShellArgs sshOpts} "$user@${name}" \
            'sudo -n bash -s' < ${pkgs.writeText "${name}-guard" guard}
        '';
      };
      node = {
        inherit sshOpts;
        hostname = name;
        sshUser = userName;
        interactiveSudo = false;
        profiles.system = {
          user = "root";
          path =
            (
              deployLib.activate.custom
              // {
                dryActivate = activate;
                boot = activate;
                test = activate;
              }
            )
              host.config.system.build.toplevel
              activate;
        };
      };
    }
  ) config.vps;
in
{
  options.vps = lib.mkOption {
    default = { };
    type = types.attrsOf (
      types.submodule {
        options = {
          alias = lib.mkOption { type = types.str; };
          autoDeploy = lib.mkEnableOption "automatic deployment after cutover";
          deployKey = lib.mkOption {
            type = types.nullOr types.path;
            default = null;
            description = "Dedicated automation public key from the private input, provisioned before cutover.";
          };
          unlockFile = lib.mkOption { type = types.str; };
          preflight = lib.mkOption {
            type = types.lines;
            default = "";
          };
          requiredUnits = lib.mkOption {
            type = types.nonEmptyListOf (
              types.strMatching "[a-zA-Z0-9@_:.-]+[.](service|socket|device|mount|automount|swap|target|path|timer|scope|slice)"
            );
            description = "Concrete systemd unit names that must be active after deployment.";
          };
        };
      }
    );
  };

  config = {
    # Never add these nodes to #deploy: that would include them in fleet rollouts.
    flake.vpsDeploy = {
      autoRollback = true;
      magicRollback = true;
      nodes = mapAttrs (_: host: host.node) hosts;
    };
    perSystem =
      { system, ... }:
      lib.optionalAttrs (system == "x86_64-linux") {
        packages = lib.concatMapAttrs (name: host: {
          "${name}-known-hosts" = host.pin;
          "${name}-preflight" = host.preflight;
        }) hosts;
        checks = lib.concatMapAttrs (
          name: host:
          mapAttrs' (check: value: nameValuePair "${name}-${check}" value) (
            deployLib.deployChecks (self.vpsDeploy // { nodes.${name} = host.node; })
          )
        ) hosts;
      };
  };
}
