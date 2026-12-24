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
        sops.secrets = lib.genAttrs' [ "google-api-key" "gpc-creds-json" ] (
          key:
          lib.nameValuePair "signscribe/${key}" {
            inherit key;
            sopsFile = ./signscribe.yaml;
            restartUnits = [ "geisha-signscribe.service" ];
          }
        );
        geisha.apps.signscribe = {
          package = inputs.signscribe.packages.x86_64-linux.default;
          secretEnvironment.GOOGLE_API_KEY = config.sops.secrets."signscribe/google-api-key".path;
          credentials."gpc_creds.json" = config.sops.secrets."signscribe/gpc-creds-json".path;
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
