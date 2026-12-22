{ config, lib, ... }:
let
  inherit (config.flake.modules) nixos;
in
{
  flake.modules.nixos.srv-geisha.imports = [ nixos.geisha-caddy ];

  flake.modules.nixos.geisha-caddy =
    { config, options, ... }:
    let
      inherit (config.geisha) sites;
      inherit (config.services) caddy;
      hasPrivateSites = lib.any (site: site.visibility == "tailnet") (builtins.attrValues sites);
      names = lib.concatLists (lib.mapAttrsToList (name: site: [ name ] ++ site.serverAliases) sites);
      validName =
        name:
        let
          labels = lib.splitString "." name;
        in
        builtins.stringLength name <= 253
        && builtins.length labels > 1
        && builtins.match ".*[a-z].*" (lib.last labels) != null
        && builtins.all (label: builtins.match "[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?" label != null) labels;
      ipv4 = "100.64.0.0/10";
      ipv6 = "fd7a:115c:a1e0::/48";
      # Caddy normally sorts directives. Keep the peer check ahead of every
      # application handler while preserving normal ordering inside the handle.
      restricted = handlers: ''
        @outside not remote_ip ${ipv4} ${ipv6}
        route {
          respond @outside 403
          handle {
            ${handlers}
          }
        }
      '';
      routes = lib.concatMapAttrs (
        name: site:
        let
          private = site.visibility == "tailnet";
          cleartext = host: "http://${host}";
        in
        lib.optionalAttrs (site.visibility != "internal") {
          ${name} = {
            inherit (site) serverAliases;
            extraConfig =
              if private then
                ''
                  tls internal
                  ${restricted site.extraConfig}
                ''
              else
                site.extraConfig;
          }
          // lib.optionalAttrs site.hasLogFormat { inherit (site) logFormat; };
        }
        // lib.optionalAttrs private {
          # Override Caddy's automatic cleartext redirect for private names.
          ${cleartext name} = {
            serverAliases = map cleartext site.serverAliases;
            logFormat = null;
            extraConfig = restricted "redir https://{host}{uri} 308";
          };
        }
      ) sites;
      declared = lib.concatMap builtins.attrNames options.services.caddy.virtualHosts.definitions;
      expected = [ "http://localhost:9080" ] ++ builtins.attrNames routes;
    in
    {
      imports = [
        nixos.geisha-site-options
        nixos.server-caddy
      ];
      assertions = [
        {
          assertion =
            builtins.all validName names && builtins.length names == builtins.length (lib.unique names);
          message = "Geisha site names and aliases must be unique lowercase FQDNs";
        }
        {
          assertion = lib.all (site: site.extraConfig != "" || site.visibility == "internal") (
            builtins.attrValues sites
          );
          message = "Geisha sites need handlers unless visibility is internal";
        }
        {
          assertion =
            lib.sort builtins.lessThan declared == lib.sort builtins.lessThan expected
            && caddy.settings == { }
            && caddy.extraConfig == ""
            && !caddy.resume
            && caddy.configFile == options.services.caddy.configFile.default;
          message = "Geisha routes must be classified through geisha.sites, except the loopback health endpoint";
        }
      ];
      services.caddy.virtualHosts = routes;

      # Reject forged Tailscale sources even before tailscaled installs its rules.
      networking.nftables = lib.mkIf hasPrivateSites {
        enable = true;
        tables.geisha_ingress = {
          family = "inet";
          content = ''
            chain input {
              type filter hook input priority -310; policy accept;
              iifname { "lo", "${config.services.tailscale.interfaceName}" } return
              ip saddr ${ipv4} drop
              ip6 saddr ${ipv6} drop
            }
          '';
        };
      };
      systemd.services.caddy = lib.mkIf hasPrivateSites {
        bindsTo = [ "nftables.service" ];
        after = [ "nftables.service" ];
      };
    };

  perSystem = { pkgs, system, ... }: {
    checks = lib.optionalAttrs (system == "x86_64-linux") {
      srv-geisha-services-vm = import ../../../tests/srv-geisha/caddy.nix {
        inherit pkgs;
        edge = nixos.geisha-caddy;
      };
    };
  };
}
