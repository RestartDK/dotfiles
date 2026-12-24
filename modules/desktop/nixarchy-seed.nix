{
  flake.modules.nixos.nixarchy-seed =
    { config, pkgs, ... }:
    let
      inherit (config.my.host) hostName userName;
      hostDir = ../../hosts/${hostName};
    in
    {
      home-manager.users.${userName} =
        { config, lib, ... }:
        {
          home.activation.traitorNixarchySeed = lib.hm.dag.entryAfter [ "nixarchySeed" ] ''
            run ${pkgs.bash}/bin/bash ${./nixarchy-seed.sh} ${hostDir} /etc/nixarchy \
              ${lib.escapeShellArg "${config.xdg.configHome}/nixarchy"} \
              ${lib.escapeShellArg "${config.xdg.stateHome}/nixarchy/traitor/${hostName}"}
          '';
        };
    };

  perSystem =
    { pkgs, lib, ... }:
    {
      checks = lib.optionalAttrs pkgs.stdenv.hostPlatform.isLinux {
        nixarchy-seed = pkgs.runCommand "nixarchy-seed-tests" { } ''
          SEED=${./nixarchy-seed.sh} bash ${../../tests/nixarchy-seed.sh}
          touch $out
        '';
      };
    };
}
