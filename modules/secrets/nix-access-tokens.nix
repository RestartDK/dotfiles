{ config, lib, ... }:

let
  cfg = config.my.secrets.nixAccessTokens;
  user = config.my.secrets.userName;
  home = config.users.users.${user}.home;
in
{
  options.my.secrets.nixAccessTokens = {
    reference = lib.mkOption {
      type = lib.types.nullOr (lib.types.strMatching "op://.+/.+/.+");
      default = null;
      description = ''
        1Password reference to a field holding a complete nix.conf line,
        `access-tokens = github.com=<token>`, for the private flake inputs.
        Null leaves the user's nix.conf alone.
      '';
    };

    path = lib.mkOption {
      type = lib.types.str;
      default = "${home}/.config/nix/access-tokens.conf";
      defaultText = lib.literalExpression ''"''${home}/.config/nix/access-tokens.conf"'';
      description = "File opnix writes the line to; the user's nix.conf includes it.";
    };
  };

  config = lib.mkIf (cfg.reference != null) {
    my.secrets.keys.nixAccessTokens = {
      inherit (cfg) reference path;
    };

    home-manager.users.${user}.xdg.configFile."nix/nix.conf".text = ''
      !include ${cfg.path}
    '';
  };
}
