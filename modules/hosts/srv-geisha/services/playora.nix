{
  flake.modules.nixos.srv-geisha =
    { config, lib, ... }:
    let
      cfg = config.geisha.playora;
      port = "13111";
    in
    {
      options.geisha.playora = {
        enable = lib.mkEnableOption "playora on Geisha";
        package = lib.mkOption {
          type = lib.types.nullOr lib.types.package;
          default = null;
          description = "Reviewed Playora Nitro server with bin/playora.";
        };
      };
      config = lib.mkIf cfg.enable {
        assertions = [
          {
            assertion = cfg.package != null;
            message = "Playora requires a reviewed Nitro release. The upstream flake only exports a development shell.";
          }
        ];
        geisha.apps.playora = lib.mkIf (cfg.package != null) {
          inherit (cfg) package;
          envFile = true;
          environment.PORT = port;
          healthUrl = "http://127.0.0.1:${port}/api/health";
        };
        geisha.sites."playora.danielkumlin.com" = lib.mkIf (cfg.package != null) {
          visibility = lib.mkDefault "public";
          serverAliases = [ "codex-hackathon.danielkumlin.com" ];
          extraConfig = "reverse_proxy 127.0.0.1:${port}";
        };
      };
    };
}
