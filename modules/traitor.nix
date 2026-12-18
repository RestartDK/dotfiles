{ config, ... }:
{
  flake.lib.githubActionsSecretReferences = config.private.githubActionsSecretReferences;

  flake.modules.homeManager.traitor =
    { config, ... }:
    {
      home.packages = [ config.my.packages.traitor ];
    };

  perSystem =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    {
      packages = {
        traitor = pkgs.stdenvNoCC.mkDerivation {
          pname = "traitor";
          version = "0.1.0";
          src = ../bin;
          dontConfigure = true;
          dontBuild = true;
          installPhase = ''
            mkdir -p $out/bin
            cp traitor $out/bin/traitor
            chmod +x $out/bin/traitor
          '';
        };
        default = config.packages.traitor;
      };

      apps = {
        traitor = {
          type = "app";
          program = "${config.packages.traitor}/bin/traitor";
        };
        default = config.apps.traitor;
      };

      checks = {
        traitor-flake-tools =
          pkgs.runCommand "traitor-flake-tools"
            {
              nativeBuildInputs = [
                config.packages.deploy-rs
                config.packages.home-manager
              ];
            }
            ''
              deploy --version
              home-manager --version
              touch $out
            '';
        traitor-github-secrets =
          pkgs.runCommand "traitor-github-secrets-tests"
            {
              nativeBuildInputs = [
                pkgs.bash
                pkgs.coreutils
                pkgs.git
                pkgs.jq
                pkgs.openssh
              ];
            }
            ''
              TRAITOR=${../bin/traitor} bash ${../tests/traitor-github-secrets.sh}
              touch $out
            '';
        traitor-sync =
          pkgs.runCommand "traitor-sync-tests"
            {
              nativeBuildInputs = [
                pkgs.bash
                pkgs.coreutils
                pkgs.git
              ]
              ++ lib.optionals pkgs.stdenv.hostPlatform.isLinux [
                pkgs.util-linux
              ];
            }
            ''
              TRAITOR=${../bin/traitor} bash ${../tests/traitor-sync.sh}
              touch $out
            '';
      };
    };
}
