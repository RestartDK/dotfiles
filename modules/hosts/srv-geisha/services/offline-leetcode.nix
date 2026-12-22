{ inputs, ... }:
{
  flake.modules.nixos.srv-geisha =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.geisha.offline-leetcode;
      rt = import ../_apps/runtime.nix { inherit lib pkgs; };
      data = import ../_apps/data.nix;
      package = inputs.offline-leetcode.packages.x86_64-linux.default;
      port = "13107";
    in
    {
      options.geisha.offline-leetcode = {
        enable = lib.mkEnableOption "offline-leetcode on Geisha";

      };
      config = lib.mkIf cfg.enable {
        systemd.services.geisha-offline-leetcode = lib.mkMerge [
          (rt.service "offline-leetcode" "${package}/bin/offline-leetcode")
          data.secrets
          {
            environment.PORT = port;
            serviceConfig.LoadCredential = [ "gpc_creds.json:${data.runtime}/offline-leetcode.json" ];
          }
        ];
        server.monitoring = {
          units = [ "geisha-offline-leetcode.service" ];
          http.offline-leetcode = "http://127.0.0.1:${port}/settings";
        };
        geisha.sites."offline-leetcode.danielkumlin.com" = {
          visibility = lib.mkDefault "public";
          extraConfig = "reverse_proxy 127.0.0.1:${port}";
        };
      };
    };
}
