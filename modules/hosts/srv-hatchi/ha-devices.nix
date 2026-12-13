{
  perSystem =
    { config, pkgs, ... }:
    {
      packages.ha-devices = pkgs.writeShellApplication {
        name = "ha-devices";
        runtimeInputs = [ pkgs.python3 ];
        text = ''
          exec python3 ${../../../bin/ha-devices} "$@"
        '';
      };

      apps.ha-devices = {
        type = "app";
        program = "${config.packages.ha-devices}/bin/ha-devices";
      };
    };
}
