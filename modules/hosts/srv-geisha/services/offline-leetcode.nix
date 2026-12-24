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
        geisha.apps.offline-leetcode = {
          package = inputs.offline-leetcode.packages.x86_64-linux.default;
          credentials."gpc_creds.json" = "offline-leetcode.json";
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
