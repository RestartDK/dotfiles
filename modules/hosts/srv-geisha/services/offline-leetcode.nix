{ inputs, ... }:
{
  flake.modules.nixos.srv-geisha =
    { config, lib, ... }:
    let
      cfg = config.geisha.offline-leetcode;
      port = "13107";
    in
    {
      options.geisha.offline-leetcode = {
        enable = lib.mkEnableOption "offline-leetcode on Geisha";
      };
      config = lib.mkIf cfg.enable {
        sops.secrets."offline-leetcode/gpc-creds-json" = {
          sopsFile = ./offline-leetcode.yaml;
          key = "gpc-creds-json";
          restartUnits = [ "geisha-offline-leetcode.service" ];
        };
        server.apps.offline-leetcode = {
          package = inputs.offline-leetcode.packages.x86_64-linux.default;
          credentials."gpc_creds.json" = config.sops.secrets."offline-leetcode/gpc-creds-json".path;
          environment.PORT = port;
          healthUrl = "http://127.0.0.1:${port}/settings";
        };
        geisha.sites."offline-leetcode.danielkumlin.com" = {
          visibility = lib.mkDefault "public";
          extraConfig = "reverse_proxy 127.0.0.1:${port}";
        };
      };
    };
}
