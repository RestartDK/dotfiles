{
  flake.modules.nixos.geisha-rest-server =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.geishaReceiver;
      dataDir = "/srv/restic";
      srvMount = {
        RequiresMountsFor = [ "/srv" ];
        AssertPathIsMountPoint = "/srv";
      };
      octet = "([1-9]?[0-9]|1[0-9]{2}|2[0-4][0-9]|25[0-5])";
      addressType = lib.types.strMatching "100[.](6[4-9]|[7-9][0-9]|1[01][0-9]|12[0-7])[.]${octet}[.]${octet}";
      runtimeFile =
        description:
        lib.mkOption {
          inherit description;
          type = lib.types.addCheck (lib.types.strMatching "/run/[a-zA-Z0-9_./-]+") (
            path: !lib.elem ".." (lib.splitString "/" path)
          );
        };
    in
    {
      options.geishaReceiver = {
        address = lib.mkOption {
          type = addressType;
          description = "Receiver's Tailscale IPv4 address.";
        };
        clientAddress = lib.mkOption {
          type = addressType;
          description = "Geisha's Tailscale IPv4 address.";
        };
        htpasswdFile = runtimeFile "Runtime htpasswd file containing only the geisha account.";
        certFile = runtimeFile "Runtime TLS server certificate chain.";
        keyFile = runtimeFile "Runtime TLS server private key.";
      };

      config = {
        assertions = [
          {
            assertion = cfg.address != cfg.clientAddress;
            message = "Geisha and its backup receiver must be separate Tailscale nodes";
          }
        ];
        networking.nftables.enable = true;
        networking.firewall = {
          enable = true;
          extraInputRules = ''
            iifname "tailscale0" ip saddr ${cfg.clientAddress} ip daddr ${cfg.address} tcp dport 8000 accept
          '';
        };

        services.restic.server = {
          enable = true;
          inherit dataDir;
          listenAddress = "${cfg.address}:8000";
          htpasswd-file = cfg.htpasswdFile;
          appendOnly = true;
          # The native privateRepos option also creates a tmpfiles entry under
          # dataDir, even with an external htpasswd file and no /srv mount.
          extraFlags = [
            "--private-repos"
            "--tls"
            "--tls-cert"
            cfg.certFile
            "--tls-key"
            cfg.keyFile
          ];
        };

        # Create the repository root only after the mount check, never during activation.
        users.users.restic.createHome = lib.mkForce false;
        systemd.sockets.restic-rest-server = {
          # tailscale0 can appear after sockets.target, or reappear after a restart.
          wantedBy = lib.mkForce [ "sys-subsystem-net-devices-tailscale0.device" ];
          bindsTo = [ "srv.mount" ];
          unitConfig = srvMount;
          socketConfig = {
            BindToDevice = "tailscale0";
            IPAddressAllow = cfg.clientAddress;
            IPAddressDeny = "any";
            ExecStartPre = "${pkgs.coreutils}/bin/install -d -o restic -g restic -m 0750 ${dataDir}";
          };
        };

        systemd.services.restic-rest-server = {
          # Only the socket should start the daemon, not multi-user.target.
          wantedBy = lib.mkForce [ ];
          unitConfig = srvMount;
          serviceConfig.ReadOnlyPaths = [
            cfg.certFile
            cfg.keyFile
          ];
          preStart = ''
            ${pkgs.gawk}/bin/awk -F: '
              NF == 0 { next }
              NF != 2 || $1 != "geisha" || $2 == "" { exit 1 }
              { accounts++ }
              END { if (accounts != 1) exit 1 }
            ' ${cfg.htpasswdFile}
          '';
        };
      };
    };
}
