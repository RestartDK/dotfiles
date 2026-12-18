_: {
  flake.modules.nixos.srv-hatchi-cache =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      keyFile = "/var/lib/nix-cache/secret";
      source = config.my.hatchi.secretFiles.cacheSigningKey;
      publicKey = "hatchi-cache-1:LrCQUUSFDL/+vRytC8mskDaygp91ALVrqAZ8jPwweJI=";
    in
    {
      nix.settings.secret-key-files = [ keyFile ];
      systemd.tmpfiles.rules = [ "d /var/lib/nix-cache 0700 root root -" ];
      services.harmonia.cache = {
        enable = true;
        signKeyPaths = [ keyFile ];
      };

      # Only restore a missing key. Neither a failed fetch nor a vault edit
      # should change an installed signing identity or block offline signing.
      systemd.sockets.harmonia.unitConfig.ConditionFileNotEmpty = keyFile;
      systemd.services = lib.mkIf (config.my.hatchi.onepassword.references.cacheSigningKey != null) {
        hatchi-cache-key = {
          description = "Restore the trusted Hatchi cache key on first boot";
          wantedBy = [ "multi-user.target" ];
          after = [ "opnix-secrets.service" ];
          unitConfig.ConditionFileNotEmpty = "!${keyFile}";
          onSuccess = [ "harmonia.socket" ];
          preStart = ''
            test "$(${config.nix.package}/bin/nix key convert-secret-to-public < ${source})" = '${publicKey}'
          '';
          serviceConfig = {
            Type = "oneshot";
            ExecStart = "${pkgs.coreutils}/bin/install -m600 -o root -g root ${source} ${keyFile}";
          };
        };
        opnix-secrets-poll.onSuccess = [ "hatchi-cache-key.service" ];
      };

      services.caddy.virtualHosts."cache.${config.my.domain}".extraConfig =
        "reverse_proxy localhost:5000";
    };
}
