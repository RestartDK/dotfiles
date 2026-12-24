{
  flake.modules.nixos.server-caddy = {
    services.caddy = {
      enable = true;
      enableReload = false;
      globalConfig = ''
        admin off
        servers {
          protocols h1 h2 h3
          strict_sni_host on
        }
      '';
      virtualHosts."http://localhost:9080" = {
        listenAddresses = [ "127.0.0.1" ];
        logFormat = null;
        extraConfig = ''
          respond /healthz 200
          respond 404
        '';
      };
    };
  };
}
