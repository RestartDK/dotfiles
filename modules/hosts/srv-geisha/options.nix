{
  flake.modules.nixos.geisha-site-options =
    { lib, ... }:
    let
      inherit (lib) mkOption types;
      site = types.submodule (
        { options, ... }:
        {
          options = {
            visibility = mkOption {
              type = types.enum [
                "public"
                "tailnet"
                "internal"
              ];
              default = "tailnet";
              description = "Who can reach this endpoint through Caddy. Internal endpoints have no route.";
            };
            extraConfig = mkOption {
              type = types.uniq types.lines;
              default = "";
              description = "Handlers from one service. Other modules may override its default visibility.";
            };
            serverAliases = mkOption {
              type = types.listOf types.str;
              default = [ ];
            };
            logFormat = mkOption {
              type = types.nullOr types.lines;
              description = "Omit for Caddy's normal access log, or set null to disable it.";
            };
            hasLogFormat = mkOption {
              type = types.bool;
              internal = true;
              readOnly = true;
              default = options.logFormat.isDefined;
            };
          };
        }
      );
    in
    {
      options.geisha.sites = mkOption {
        type = types.attrsOf site;
        default = { };
        description = "Geisha endpoints keyed by FQDN, with one service owning each site.";
      };
    };
}
