{ inputs, ... }:
{
  flake.modules.nixos.srv-geisha =
    { config, lib, ... }:
    let
      cfg = config.geisha.oncall;
      packages = inputs.oncall.packages.x86_64-linux;
      host = "oncall.danielkumlin.com";
      port = "13112";
      secretKeys = {
        ELEVENLABS_API_KEY = "elevenlabs-api-key";
        ELEVENLABS_AGENT_ID = "elevenlabs-agent-id";
        GOOGLE_GENERATIVE_AI_API_KEY = "google-generative-ai-api-key";
        LINEAR_OAUTH_CLIENT_ID = "linear-oauth-client-id";
        LINEAR_OAUTH_CLIENT_SECRET = "linear-oauth-client-secret";
        SESSION_SECRET = "session-secret";
      };
    in
    {
      options.geisha.oncall = {
        enable = lib.mkEnableOption "oncall on Geisha";
      };
      config = lib.mkIf cfg.enable {
        sops.secrets = lib.mapAttrs' (
          _: key:
          lib.nameValuePair "oncall/${key}" {
            inherit key;
            sopsFile = ./oncall.yaml;
            restartUnits = [ "geisha-oncall-server.service" ];
          }
        ) secretKeys;
        geisha.apps.oncall-server = {
          package = packages.server;
          executable = "server";
          secretEnvironment = lib.mapAttrs (_: key: config.sops.secrets."oncall/${key}".path) secretKeys;
          environment = {
            PORT = port;
            PUBLIC_ORIGIN = "https://${host}";
          };
          healthUrl = "http://127.0.0.1:${port}/health";
        };
        geisha.sites.${host} = {
          visibility = lib.mkDefault "public";
          extraConfig = ''
            handle_path /api/* {
              reverse_proxy 127.0.0.1:${port}
            }
            handle {
              ${config.geisha.caddy.spa packages.client}
            }
          '';
        };
      };
    };
}
