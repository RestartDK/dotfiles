{
  flake.modules.nixos.network =
    { lib, ... }:
    let
      inherit (lib) mkOption types;
    in
    {
      options.my.domain = mkOption {
        type = types.strMatching "[a-z0-9.-]+\\.[a-z]+";
        default = "example.invalid";
        description = "Public domain the house serves from. Shared by every host that terminates TLS for it. The real value comes from the private input, so the public tree carries only this placeholder.";
      };
      options.my.hosts = mkOption {
        default = { };
        description = "Tailnet hosts, with optional LAN addresses, wired MAC addresses and SSH host keys.";
        type = types.attrsOf (
          types.submodule {
            options = {
              lan = mkOption {
                type = types.nullOr (types.strMatching "[0-9.]+");
                default = null;
              };
              tailnet = mkOption { type = types.strMatching "[0-9.]+"; };
              sshHostKey = mkOption {
                type = types.nullOr types.str;
                default = null;
              };
              mac = mkOption {
                type = types.nullOr (types.strMatching "([[:xdigit:]]{2}:){5}[[:xdigit:]]{2}");
                default = null;
              };
            };
          }
        );
      };
      options.my.network = mkOption {
        default = null;
        description = "The house network: the addressing and firewall zones every host shares.";
        type = types.nullOr (
          types.submodule {
            options = {
              broadcast = mkOption {
                type = types.strMatching "[0-9.]+";
                description = "IPv4 broadcast address of the wired LAN.";
              };
              dnsAnswer = mkOption { type = types.strMatching "[0-9.]+"; };
              clientNetworks = mkOption { type = types.listOf (types.strMatching "[0-9a-fA-F:./]+"); };
              adminNetworks = mkOption { type = types.listOf (types.strMatching "[0-9a-fA-F:./]+"); };
              upstreamDNS = mkOption { type = types.listOf types.str; };
              ssid = mkOption {
                type = types.str;
                default = "example";
                description = "The wireless SSID the IoT leg joins. The real value comes from the private input, so the public tree carries only this placeholder.";
              };
              iotLink = mkOption {
                description = "The wireless leg's own subnet and the gateway the routed path uses, so the public tree carries no addresses.";
                type = types.submodule {
                  options = {
                    network = mkOption { type = types.strMatching "[0-9.]+/[0-9]+"; };
                    gateway = mkOption { type = types.strMatching "[0-9.]+"; };
                  };
                };
              };
              sonos = mkOption {
                default = [ ];
                description = "Speaker addresses, for the integrations whose discovery does not reach them.";
                type = types.listOf (types.strMatching "[0-9.]+");
              };
            };
          }
        );
      };
    };

}
