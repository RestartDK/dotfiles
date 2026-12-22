{
  flake.modules.nixos.srv-geisha =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.geisha.playora;
      rt = import ../_apps/runtime.nix { inherit lib pkgs; };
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
        systemd.services.geisha-playora = lib.mkIf (cfg.package != null) (
          lib.mkMerge [
            (rt.service "playora" "${cfg.package}/bin/playora")
            (rt.envFile "playora")
            { environment.PORT = port; }
          ]
        );
        services.caddy.virtualHosts."playora.danielkumlin.com" = lib.mkIf (cfg.package != null) {
          serverAliases = [ "codex-hackathon.danielkumlin.com" ];
          extraConfig = "reverse_proxy 127.0.0.1:${port}";
        };
      };
    };
}
