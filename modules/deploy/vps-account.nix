{ config, lib, ... }:
let
  inherit (config.private) sshPublicKeys;
  keyText = path: lib.strings.trim (builtins.readFile path);
  keyId = key: builtins.elemAt (lib.splitString " " key) 1;
  account = config.flake.modules.nixos.deploy;
in
{
  flake.modules.nixos = lib.mapAttrs (
    name: spec:
    { config, pkgs, ... }:
    let
      enabled = spec.deployKey != null;
      key = keyText spec.deployKey;
      otherKeys = map (path: keyId (keyText path)) [
        sshPublicKeys.ciDeploy
        sshPublicKeys.homelab
        sshPublicKeys.${spec.alias}
      ];
    in
    {
      imports = lib.optional enabled account;
      assertions = [
        {
          assertion = !spec.autoDeploy || enabled;
          message = "${name}: provision a dedicated deployment key before enabling automatic rollout";
        }
        {
          assertion =
            !enabled
            || (
              builtins.match "ssh-ed25519 [A-Za-z0-9+/]{68}( [^\n]*)?" key != null
              && !builtins.elem (keyId key) otherKeys
            );
          message = "${name}: the deployment key must be a separate Ed25519 public key";
        }
      ];
    }
    // lib.optionalAttrs enabled {
      my.deploy = {
        userName = "vps-deploy";
        publicKeyFile = pkgs.writeText "${name}-deployment.pub" "restrict ${key}\n";
      };
      services.openssh.settings.AllowUsers = lib.mkAfter [ config.my.deploy.userName ];
    }
  ) config.vps;
}
