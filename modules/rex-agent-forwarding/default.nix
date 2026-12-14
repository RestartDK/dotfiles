{
  flake.modules.homeManager.rex-agent-forwarding =
    {
      config,
      lib,
      pkgs,
      ...
    }:

    let
      cfg = config.my.rexAgentForwarding;
      forward = pkgs.writeShellApplication {
        name = "rex-agent-forward";
        runtimeInputs = [
          config.programs.rex.package
          pkgs.openssh
          pkgs.python3
        ];
        text = ''
          exec python3 ${./forward.py} "$@"
        '';
      };
    in
    {
      options.my.rexAgentForwarding = {
        enable = lib.mkEnableOption "SSH agent forwarding to all Rex sessions on one trusted host";

        host = lib.mkOption {
          type = lib.types.strMatching "[a-zA-Z0-9][a-zA-Z0-9._-]*";
          description = "Trusted SSH host alias whose Rex sessions may use the agent.";
        };

        agentSocket = lib.mkOption {
          type = lib.types.strMatching "/.+";
          description = "Absolute path to the local SSH agent socket to forward.";
        };

        requiredPublicKeys = lib.mkOption {
          type = lib.types.listOf (lib.types.strMatching "/.+[.]pub");
          default = [ ];
          description = "Public key files whose identities must be loaded before connecting to Rex.";
        };

        interval = lib.mkOption {
          type = lib.types.ints.positive;
          default = 30;
          description = "Seconds between checks for new sessions and lost forwards.";
        };
      };

      config = lib.mkIf cfg.enable {
        assertions = [
          {
            assertion = pkgs.stdenv.hostPlatform.isDarwin && config.programs.rex.enable;
            message = "my.rexAgentForwarding requires macOS and programs.rex.enable.";
          }
        ];

        home.file.".local/bin/rex-agent-forward".source = lib.getExe forward;

        launchd.agents.rex-agent-forwarding = {
          enable = true;
          config = {
            ProgramArguments = [
              (lib.getExe forward)
              "--host"
              cfg.host
              "--agent"
              cfg.agentSocket
              "--interval"
              (toString cfg.interval)
            ]
            ++ lib.concatMap (key: [
              "--require-key"
              key
            ]) cfg.requiredPublicKeys;
            KeepAlive = true;
            RunAtLoad = true;
            StandardErrorPath = "${config.home.homeDirectory}/Library/Logs/rex-agent-forwarding.log";
          };
        };
      };
    };
}
