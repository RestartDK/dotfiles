{
  hatchi.credentialNames = [ "nextcloudPassword" ];

  flake.modules.nixos.srv-hatchi =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      port = 11000;
      name = "nextcloud.${config.my.domain}";
    in
    {
      my.hatchi.dashboard.sites.nextcloud = {
        title = "Nextcloud";
        address = "127.0.0.1:${toString port}";
        healthPath = "/status.php";
      };

      services.nextcloud = {
        enable = true;
        package = pkgs.nextcloud33;
        hostName = name;
        https = true;
        datadir = "/srv/nextcloud";
        database.createLocally = true;
        configureRedis = true;
        config = {
          dbtype = "pgsql";
        };
        settings = {
          trusted_proxies = [ "127.0.0.1" ];
          overwriteprotocol = "https";
        };
      };
      services.nginx.virtualHosts.${name} = {
        listen = [
          {
            addr = "127.0.0.1";
            inherit port;
          }
        ];
        forceSSL = lib.mkForce false;
        enableACME = lib.mkForce false;
      };
      systemd.services = {
        # An nginx restart can pull in setup before multi-user.target starts Redis.
        nextcloud-setup = {
          requires = [ "redis-nextcloud.service" ];
          after = [ "redis-nextcloud.service" ];
        };
        nextcloud-admin = {
          description = "Bootstrap the first Nextcloud administrator";
          wantedBy = [ "multi-user.target" ];
          requires = [ "nextcloud-setup.service" ];
          after = [ "nextcloud-setup.service" ];
          serviceConfig = {
            Type = "oneshot";
            RemainAfterExit = true;
            User = "nextcloud";
            LoadCredential = [ "adminpass:${config.my.hatchi.secretFiles.nextcloudPassword}" ];
          };
          script = ''
            users=$(${lib.getExe config.services.nextcloud.occ} user:list --limit=1 --output=json)
            if [ "$(${pkgs.jq}/bin/jq 'length' <<< "$users")" -eq 0 ]; then
              export NC_PASS="$(< "$CREDENTIALS_DIRECTORY/adminpass")"
              ${lib.getExe config.services.nextcloud.occ} user:add --password-from-env --group=admin daniel
            fi
          '';
        };
        nginx = {
          requires = [ "nextcloud-admin.service" ];
          after = [ "nextcloud-admin.service" ];
        };
      };
      services.postgresql.enableTCPIP = false;
      services.caddy.virtualHosts.${name}.extraConfig = "reverse_proxy 127.0.0.1:${toString port}";
      my.hatchi.stateUnits = [
        "nextcloud-admin"
        "nextcloud-setup"
        "nextcloud-cron"
        "nextcloud-update-db"
        "phpfpm-nextcloud"
        "nginx"
        "postgresql"
        "postgresql-setup"
        "redis-nextcloud"
      ];
    };
}
