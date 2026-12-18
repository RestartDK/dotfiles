{
  hatchi.credentialNames = [
    "adguardPasswordHash"
    "adguardGlanceAuth"
  ];

  flake.modules.nixos.srv-hatchi =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      network = config.my.network;
      domain = config.my.domain;
    in
    {
      my.hatchi.dashboard.sites.adguard = {
        title = "AdGuard";
        address = config.services.adguardhome.settings.http.address;
        healthPath = "/login.html";
        icon = "sh:adguard-home";
      };

      services.adguardhome = {
        enable = true;
        mutableSettings = false;
        settings = {
          http.address = "127.0.0.1:3000";
          users = [
            {
              name = "daniel";
              password = "@hatchi-adguard-hash@";
            }
          ];
          dns = {
            bind_hosts = [
              "0.0.0.0"
              "::"
            ];
            port = 53;
            upstream_dns = if network == null then [ ] else network.upstreamDNS;
            bootstrap_dns = [ ];
            use_private_ptr_resolvers = false;
          };
          filtering = {
            protection_enabled = true;
            filtering_enabled = true;
            rewrites = lib.optionals (network != null) [
              {
                domain = "*.${domain}";
                answer = network.dnsAnswer;
                enabled = true;
              }
            ];
          };
          filters = [ ];
        };
      };
      services.caddy.virtualHosts."adguard.${domain}".extraConfig =
        "reverse_proxy ${config.services.adguardhome.settings.http.address}";
      my.hatchi.secretFiles.adguardConfig = "/run/hatchi-secrets/AdGuardHome.yaml";
      systemd.services.hatchi-secret-files =
        lib.mkIf (config.my.hatchi.onepassword.references.adguardPasswordHash != null)
          {
            script = lib.mkBefore (
              let
                adguardConfig = pkgs.writeText "AdGuardHome.yaml" (
                  builtins.toJSON config.services.adguardhome.settings
                );
                target = config.my.hatchi.secretFiles.adguardConfig;
              in
              ''
                ${pkgs.coreutils}/bin/install -m400 ${adguardConfig} ${target}
                ${pkgs.replace-secret}/bin/replace-secret '@hatchi-adguard-hash@' ${config.my.hatchi.secretFiles.adguardPasswordHash} ${target}
              ''
            );
          };
      systemd.services.adguardhome = {
        serviceConfig.LoadCredential = [
          "config:${config.my.hatchi.secretFiles.adguardConfig}"
        ];
        preStart = lib.mkForce ''
          ${pkgs.coreutils}/bin/install -m600 "$CREDENTIALS_DIRECTORY/config" "$STATE_DIRECTORY/AdGuardHome.yaml"
          ${lib.getExe config.services.adguardhome.package} --check-config -c "$STATE_DIRECTORY/AdGuardHome.yaml"
        '';
      };
      my.hatchi.stateUnits = [ "adguardhome" ];
    };
}
