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
      cfg = config.geisha.signscribe;
      rt = import ../_apps/runtime.nix { inherit lib pkgs; };
      data = import ../_apps/data.nix;
      package = inputs.signscribe.packages.x86_64-linux.default;
      port = "13108";
    in
    {
      options.geisha.signscribe = {
        enable = lib.mkEnableOption "signscribe on Geisha";

      };
      config = lib.mkIf cfg.enable {
        systemd.services.geisha-signscribe = lib.mkMerge [
          (rt.service "signscribe" "${package}/bin/signscribe")
          (rt.envFile "signscribe")
          {
            environment.PORT = port;
            serviceConfig.LoadCredential = [ "gpc_creds.json:${data.runtime}/signscribe.json" ];
          }
        ];
        server.monitoring = {
          units = [ "geisha-signscribe.service" ];
          http.signscribe = "http://127.0.0.1:${port}/";
        };
        geisha.sites."signscribe.danielkumlin.com" = {
          visibility = lib.mkDefault "public";
          extraConfig = "reverse_proxy 127.0.0.1:${port}";
        };
      };
    };
}
