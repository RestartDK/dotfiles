{ inputs, ... }:
{
  flake.modules.nixos.srv-geisha =
    { config, lib, ... }:
    let
      cfg = config.geisha.signscribe;
      port = "13108";
    in
    {
      options.geisha.signscribe = {
        enable = lib.mkEnableOption "signscribe on Geisha";
      };
      config = lib.mkIf cfg.enable {
        geisha.apps.signscribe = {
          package = inputs.signscribe.packages.x86_64-linux.default;
          envFile = true;
          credentials."gpc_creds.json" = "signscribe.json";
          environment.PORT = port;
          healthUrl = "http://127.0.0.1:${port}/";
        };
        geisha.sites."signscribe.danielkumlin.com" = {
          visibility = lib.mkDefault "public";
          extraConfig = "reverse_proxy 127.0.0.1:${port}";
        };
      };
    };
}
