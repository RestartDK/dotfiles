{
  flake.modules.nixos.srv-hatchi =
    { lib, ... }:
    let
      inherit (lib) mkOption types;
      endpoint = types.strMatching "[a-zA-Z0-9.-]+:[0-9]+";
    in
    {
      options.my.hatchi = {
        dashboard.sites = mkOption {
          internal = true;
          default = { };
          type = types.attrsOf (
            types.submodule (
              { name, ... }: {
                options = {
                  title = mkOption { type = types.str; };
                  address = mkOption { type = endpoint; };
                  healthPath = mkOption {
                    type = types.str;
                    default = "/";
                  };
                  icon = mkOption {
                    type = types.str;
                    default = "sh:${name}";
                  };
                };
              }
            )
          );
        };
        remoteNana = mkOption {
          default = null;
          type = types.nullOr (
            types.submodule {
              options = {
                ollama = mkOption { type = endpoint; };
                opencode = mkOption { type = endpoint; };
                nodeExporter = mkOption { type = endpoint; };
                glanceAgent = mkOption { type = endpoint; };
              };
            }
          );
        };
        stateUnits = mkOption {
          type = types.listOf types.str;
          default = [ ];
          internal = true;
        };
        mediaUnits = mkOption {
          type = types.listOf types.str;
          default = [ ];
          internal = true;
        };
      };
    };
}
