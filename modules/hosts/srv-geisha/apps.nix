{
  flake.modules.nixos.srv-geisha-apps =
    { lib, ... }:
    {
      imports = [
        ./_apps/services.nix
        ./_apps/containers.nix
      ];

      options.my.geishaApps = {
        packages = lib.mkOption {
          type = lib.types.attrsOf lib.types.package;
          default = { };
          description = "Selected service packages by catalog name, supplied independently by the host.";
        };
        stacks = lib.mkOption {
          type = lib.types.listOf (
            lib.types.enum [
              "rustdesk"
              "excalidraw"
              "umami"
              "sparkyfitness"
            ]
          );
          default = [ ];
          description = "Upstream stacks to start after restoring their data.";
        };
        stores = lib.mkOption {
          type = lib.types.listOf (
            lib.types.enum [
              "capstone-postgres"
              "holodeck-postgres"
              "holodeck-redis"
              "flox-postgres"
              "flox-redis"
              "dandori-postgres"
              "umami-postgres"
              "sparkyfitness-postgres"
            ]
          );
          default = [ ];
          description = "Additional restored stores to run without their clients, e.g. for recovery checks.";
        };
        runtimeDirectory = lib.mkOption {
          type = lib.types.strMatching "/run/[a-zA-Z0-9._/-]+";
          default = "/run/geisha-apps";
          description = "Root-only runtime files provisioned outside the Nix store.";
        };
        trustedAuthPort = lib.mkOption {
          type = lib.types.nullOr lib.types.port;
          default = null;
          description = "Local forward-auth /verify endpoint for trusted operators. Without it, code execution services have no Caddy routes.";
        };
      };
    };
}
