{
  flake.modules.nixos.srv-geisha =
    { config, lib, ... }:
    let
      cfg = config.geisha.rustdesk;
      dir = "${config.geisha.dataRoot}/rustdesk";
      identity = {
        unitConfig.AssertFileNotEmpty = [
          "${dir}/id_ed25519"
          "${dir}/id_ed25519.pub"
        ];
        serviceConfig = {
          DynamicUser = lib.mkForce false;
          StateDirectory = lib.mkForce [ ];
          RuntimeDirectory = "rustdesk";
          WorkingDirectory = lib.mkForce "/run/rustdesk/identity";
          BindPaths = [ "${dir}:/run/rustdesk/identity" ];
          ProtectSystem = "strict";
        };
        preStart = ''
          for file in id_ed25519 id_ed25519.pub; do
            test -f "$file" && test -s "$file" && test ! -L "$file" || exit 1
          done
        '';
      };
    in
    {
      options.geisha.rustdesk = {
        enable = lib.mkEnableOption "rustdesk on Geisha";
        relayHost = lib.mkOption {
          type = lib.types.nonEmptyStr;
          description = "Approved DNS name advertised to existing RustDesk clients for relay connections.";
        };
      };
      config = lib.mkIf cfg.enable {
        services.rustdesk-server = {
          enable = true;
          openFirewall = false;
          signal.relayHosts = [ cfg.relayHost ];
        };
        geisha.backup.files = [ "rustdesk" ];
        server.monitoring = {
          units = [
            "rustdesk-signal.service"
            "rustdesk-relay.service"
          ];
          tcp.rustdesk-signal = "127.0.0.1:21116";
          tcp.rustdesk-relay = "127.0.0.1:21117";
        };
        geisha.unitPolicy.rustdesk-signal.restored = "rustdesk";
        geisha.unitPolicy.rustdesk-relay.restored = "rustdesk";
        systemd.services.rustdesk-signal = identity;
        systemd.services.rustdesk-relay = identity;
      };
    };
}
