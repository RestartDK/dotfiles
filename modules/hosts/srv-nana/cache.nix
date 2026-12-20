{
  flake.modules.nixos.srv-nana-cache =
    {
      config,
      lib,
      ...
    }:
    let
      cacheHost = "cache.${config.my.domain}";
    in
    {
      # Keep the TLS hostname resolvable while Hatchi restarts AdGuard.
      networking.hosts.${config.my.hosts.hatchi.lan} = [ cacheHost ];

      nix.settings = {
        extra-substituters = [ "https://${cacheHost}" ];
        extra-trusted-public-keys = [
          "hatchi-cache-1:LrCQUUSFDL/+vRytC8mskDaygp91ALVrqAZ8jPwweJI="
        ];
      };

      networking.nameservers = lib.mkForce [
        config.my.hosts.hatchi.lan
        config.my.hosts.hatchi.tailnet
        "1.1.1.1"
        "1.0.0.1"
      ];

      # A connection profile that pins its own DNS outranks the list above, because
      # NetworkManager registers with a better resolvconf metric than the static entry.
      networking.networkmanager.dns = "none";
    };

}
