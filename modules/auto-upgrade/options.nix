{ ... }:
{
  flake.modules.generic.auto-upgrade-options =
    { config, lib, ... }:

    # Shared by the NixOS and nix-darwin implementations next to this file: a
    # daily rebuild of this machine from the flake on GitHub, for machines that
    # deploy.yml cannot push to because they sleep or leave the network.
    let
      cfg = config.my.autoUpgrade;
    in
    {
      options.my.autoUpgrade = {
        enable = lib.mkEnableOption "a daily rebuild of this machine from the flake on GitHub";

        flake = lib.mkOption {
          type = lib.types.str;
          default = "github:RestartDK/dotfiles";
          description = "Flake to rebuild from. Its default branch carries the input bumps merged from update-flake-lock.yml.";
        };

        host = lib.mkOption {
          type = lib.types.str;
          default = config.networking.hostName;
          defaultText = lib.literalExpression "config.networking.hostName";
          description = "Configuration in the flake to switch to.";
        };

        hour = lib.mkOption {
          type = lib.types.ints.between 0 23;
          default = 4;
          description = "Hour of the daily run. A machine asleep at that time runs it on wake.";
        };

        minute = lib.mkOption {
          type = lib.types.ints.between 0 59;
          default = 30;
          description = "Minute of the daily run.";
        };

        accessTokenReference = lib.mkOption {
          type = lib.types.nullOr (lib.types.strMatching "op://.+/.+/.+");
          default = null;
          description = ''
            1Password reference to a read-only GitHub token for the private flake
            inputs. Root cannot use Daniel's SSH or 1Password agent, so without it
            a rebuild fails whenever a private input moves.
          '';
        };

        tokenPath = lib.mkOption {
          type = lib.types.str;
          default = "/etc/auto-upgrade-github-token";
          description = "Root-only file opnix writes the token to.";
        };
      };

      config = lib.mkIf (cfg.enable && cfg.accessTokenReference != null) {
        my.secrets.keys.autoUpgradeGithubToken = {
          reference = cfg.accessTokenReference;
          path = cfg.tokenPath;
          owner = "root";
          mode = "0400";
        };
      };
    };

}
