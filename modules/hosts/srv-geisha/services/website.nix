{ inputs, self, ... }:
let
  domain = "danielkumlin.com";
  site = inputs.website.packages.x86_64-linux.default;
in
{
  flake.modules.nixos.srv-geisha =
    { config, lib, ... }:
    {
      options.geisha.website.enable = lib.mkEnableOption "Daniel's static portfolio";

      config = lib.mkIf config.geisha.website.enable {
        geisha.sites.${domain} = {
          visibility = lib.mkDefault "public";
          extraConfig = ''
            root * ${site}
            file_server
          '';
        };
        server.monitoring.http.website = lib.mkIf (
          config.geisha.sites.${domain}.visibility == "public"
        ) "https://${domain}/";
      };
    };

  perSystem =
    {
      lib,
      pkgs,
      system,
      ...
    }:
    {
      checks = lib.optionalAttrs (system == "x86_64-linux") {
        srv-geisha-website = import ../../../../tests/srv-geisha/website.nix {
          inherit domain pkgs site;
          host = self.nixosConfigurations.srv-geisha;
        };
      };
    };
}
