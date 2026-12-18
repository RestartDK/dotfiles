{ inputs, ... }:
{
  flake.modules.nixos.srv-hatchi =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    {
      services.tailscale = {
        enable = true;
        package =
          inputs.llm-agents.inputs.nixpkgs.legacyPackages.${pkgs.stdenv.hostPlatform.system}.tailscale;
        openFirewall = false;
        extraSetFlags = [
          "--netfilter-mode=off"
        ]
        ++ lib.optional (config.my.network != null) "--advertise-routes=${config.my.network.dnsAnswer}/32";
      };
    };
}
