{
  hatchi.credentialNames = [
    "minifluxAdmin"
    "minifluxApiKey"
  ];

  flake.modules.nixos.srv-hatchi =
    { config, ... }:
    let
      address = config.services.miniflux.config.LISTEN_ADDR;
    in
    {
      my.hatchi.dashboard.sites.miniflux = {
        title = "Miniflux";
        inherit address;
        healthPath = "/healthcheck";
      };

      services.miniflux = {
        enable = true;
        adminCredentialsFile = config.my.hatchi.secretFiles.minifluxAdmin;
        config = {
          LISTEN_ADDR = "127.0.0.1:12000";
          BASE_URL = "https://miniflux.${config.my.domain}";
        };
      };

      services.caddy.virtualHosts."miniflux.${config.my.domain}".extraConfig = "reverse_proxy ${address}";
      my.hatchi.stateUnits = [ "miniflux" ];
    };
}
