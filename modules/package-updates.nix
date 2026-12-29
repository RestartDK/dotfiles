{ lib, ... }:
{
  perSystem =
    { config, pkgs, ... }:
    let
      # Updaters run on the maintenance host, even for apps built on another platform.
      updatable = lib.filterAttrs (_: package: package ? updateScript) config.localPackages;
      runUpdate =
        name: package:
        let
          script = package.updateScript;
          command = script.command or script;
        in
        ''
          echo ${lib.escapeShellArg "Updating ${name}"}
          UPDATE_NIX_ATTR_PATH=${lib.escapeShellArg name} \
            ${lib.escapeShellArgs (lib.toList command)}
        '';
    in
    {
      apps.update-packages = {
        type = "app";
        program = lib.getExe (
          pkgs.writeShellApplication {
            name = "update-packages";
            text = lib.concatStringsSep "\n" (lib.mapAttrsToList runUpdate updatable);
          }
        );
      };
    };
}
