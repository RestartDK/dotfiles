{
  hatchi.credentialNames = [ "cloudflare" ];

  flake.modules.nixos.srv-hatchi =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      domain = config.my.domain;
      remote = config.my.hatchi.remoteNana;
      remoteProxy =
        service:
        if remote == null then
          ''respond "Nana endpoint deferred" 503''
        else
          "reverse_proxy ${remote.${service}}";
      names = lib.concatMap (host: [ host.hostName ] ++ host.serverAliases) (
        builtins.attrValues config.services.caddy.virtualHosts
      );
      validName =
        name:
        lib.hasSuffix ".${domain}" name
        && builtins.stringLength name <= 253
        && builtins.all (label: builtins.match "[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?" label != null) (
          lib.splitString "." name
        );
    in
    {
      options.my.hatchi.edgeNames = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        readOnly = true;
        internal = true;
      };
      options.services.caddy.virtualHosts = lib.mkOption {
        type = lib.types.attrsOf (lib.types.submodule { useACMEHost = lib.mkDefault domain; });
      };
      config = {
        my.hatchi.edgeNames = names;
        assertions = [
          {
            assertion =
              builtins.all validName names && builtins.length names == builtins.length (lib.unique names);
            message = "Hatchi Caddy routes must be unique FQDNs below the configured domain";
          }
          {
            assertion = config.services.caddy.settings == { } && config.services.caddy.extraConfig == "";
            message = "Hatchi routes must use native Caddy virtualHosts";
          }
        ];
        services.caddy = {
          enable = true;
          package = pkgs.caddy;
          openFirewall = false;
          virtualHosts = {
            "ollama.${domain}".extraConfig = remoteProxy "ollama";
            "opencode.${domain}".extraConfig = remoteProxy "opencode";
          };
        };
        security.acme = {
          acceptTerms = true;
          defaults.email = null;
          certs.${domain} = {
            extraDomainNames = [ "*.${domain}" ];
            dnsProvider = "cloudflare";
            dnsResolver = "1.1.1.1:53";
            environmentFile = config.my.hatchi.secretFiles.cloudflare;
            group = "caddy";
          };
        };
        systemd.services =
          lib.genAttrs
            (lib.optionals (builtins.hasAttr domain config.security.acme.certs) [
              "acme-${domain}"
              "acme-order-renew-${domain}"
            ])
            (_: {
              requires = [ config.my.hatchi.secretService ];
              after = [ config.my.hatchi.secretService ];
              partOf = [ config.my.hatchi.secretService ];
            });
      };
    };
}
