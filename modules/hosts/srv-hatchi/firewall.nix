{
  flake.modules.nixos.srv-hatchi =
    { config, lib, ... }:
    let
      network = config.my.network;
      networks =
        if network == null then
          {
            clientNetworks = [ ];
            adminNetworks = [ ];
          }
        else
          network;
      ingress =
        ranges: protocols: ports:
        lib.concatMapStringsSep "\n" (
          range:
          "${
            if lib.hasInfix ":" range then "ip6" else "ip"
          } saddr ${range} meta l4proto { ${protocols} } th dport { ${ports} } accept"
        ) ranges;
    in
    {
      networking.nftables.enable = true;
      networking.firewall = {
        enable = true;
        trustedInterfaces = lib.mkForce [ "lo" ];
        allowedTCPPorts = lib.mkForce [ ];
        allowedUDPPorts = lib.mkForce [ ];
        interfaces.tailscale0.allowedTCPPorts = [
          22
          80
          443
        ];
        interfaces.tailscale0.allowedUDPPorts = [ 53 ];
        extraInputRules = ''
          ${ingress networks.clientNetworks "tcp, udp" "53"}
          ${ingress networks.clientNetworks "tcp" "80, 443"}
          ${ingress networks.clientNetworks "udp" "443"}
          ${ingress networks.clientNetworks "tcp" "1400-1500"}
          ${ingress networks.adminNetworks "tcp" "22"}
          udp dport ${toString config.services.tailscale.port} accept
        '';
      };
    };
}
