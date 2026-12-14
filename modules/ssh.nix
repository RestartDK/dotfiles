{
  flake.modules.nixos.ssh =
    _:

    {
      services.openssh = {
        enable = true;
        settings = {
          PasswordAuthentication = false;
          KbdInteractiveAuthentication = false;
          PermitRootLogin = "prohibit-password";
        };
      };

      networking.firewall.allowedTCPPorts = [ 22 ];
    };

  flake.modules.homeManager.work-ssh =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.my.workSSH;
      identity =
        purpose:
        lib.mkOption {
          type = lib.types.strMatching "[a-zA-Z0-9][a-zA-Z0-9._-]*";
          description = "Filename of the ${purpose} key under ~/.ssh.";
        };
      socket = "${config.home.homeDirectory}/.ssh/openssh-agent.sock";
      githubKey = "${config.home.homeDirectory}/.ssh/${cfg.identities.github}";
      titanKey = "~/.ssh/${cfg.identities.titan}";
    in
    {
      options.my.workSSH = {
        enable = lib.mkEnableOption "work SSH identities for GitHub and Titan";
        identities.github = identity "GitHub authentication";
        identities.titan = identity "Titan login and commit signing";
      };

      config = lib.mkIf cfg.enable {
        programs.ssh.settings = {
          "github.com" = lib.hm.dag.entryBefore [ "*" ] {
            IdentityAgent = ''"${socket}"'';
            IdentityFile = githubKey;
            IdentitiesOnly = true;
            AddKeysToAgent = true;
          };
          titan.IdentityFile = titanKey;
          "titan-2".IdentityFile = titanKey;
        };

        # Rex can need GitHub before the first local GitHub connection.
        # The encrypted Titan key still unlocks on interactive login.
        launchd.agents.work-github-key = {
          enable = true;
          config = {
            RunAtLoad = true;
            WatchPaths = [ socket ];
            EnvironmentVariables = {
              SSH_AUTH_SOCK = socket;
              SSH_ASKPASS_REQUIRE = "never";
            };
            ProgramArguments = [
              "${pkgs.openssh}/bin/ssh-add"
              "-q"
              githubKey
            ];
          };
        };
      };
    };

  flake.modules.homeManager.ssh =
    {
      config ? { },
      lib,
      pkgs,
      network,
      ...
    }:

    let
      isDarwin = pkgs.stdenv.hostPlatform.isDarwin;
      quote = s: "\"${s}\"";
      onePasswordAgent = "${config.home.homeDirectory}/Library/Group Containers/2BUA8C4S2C.com.1password/t/agent.sock";
      opensshAgent = "${config.home.homeDirectory}/.ssh/openssh-agent.sock";
      titanAuth =
        if isDarwin then
          {
            IdentityAgent = quote opensshAgent;
            IdentityFile = lib.mkDefault "~/.ssh/id_mldsa44_ed25519";
            IdentitiesOnly = true;
            AddKeysToAgent = true;
            ForwardAgent = quote opensshAgent;
          }
        else
          { ForwardAgent = true; };
      agentIdentities =
        keys:
        if isDarwin then
          {
            IdentityFile = keys;
            IdentitiesOnly = true;
          }
        else
          { };
      fleetIdentity =
        if isDarwin then
          { }
        else
          {
            IdentityFile = "/run/onepassword-ssh/id_ed25519";
            IdentitiesOnly = true;
          };
    in
    {
      programs.ssh = {
        enable = true;
        package = pkgs.openssh;
        enableDefaultConfig = false;
        settings = {
          nana-lan = lib.hm.dag.entryBefore [ "nana" ] {
            header = "Match host nana,srv-nana exec \"ping -c 1 -n -W 1 ${network.hosts.nana.lan} >/dev/null 2>&1\"";
            HostName = network.hosts.nana.lan;
          };
          hatchi-lan = lib.hm.dag.entryBefore [ "hatchi" ] {
            header = "Match host hatchi,srv-hatchi exec \"ping -c 1 -n -W 1 ${network.hosts.hatchi.lan} >/dev/null 2>&1\"";
            HostName = network.hosts.hatchi.lan;
          };

          nana = {
            header = "Host nana srv-nana";
            HostName = network.hosts.nana.tailnet;
            User = "dkumlin";
          }
          // agentIdentities [
            "~/.ssh/nana.pub"
            "~/.ssh/ci-deploy.pub"
          ]
          // fleetIdentity;

          hatchi = {
            header = "Host hatchi srv-hatchi";
            HostName = network.hosts.hatchi.tailnet;
            User = "dkumlin";
          }
          // agentIdentities [
            "~/.ssh/hatchi.pub"
            "~/.ssh/ci-deploy.pub"
          ]
          // fleetIdentity;

          titan = {
            HostName = "titan";
            Port = 2222;
            User = "daniel";
          }
          // titanAuth;

          "titan-2" = {
            HostName = "titan-2";
            Port = 2222;
            User = "daniel";
          }
          // titanAuth;
        }
        // (
          if isDarwin then
            {
              "*" = {
                IdentityAgent = quote onePasswordAgent;
              };
            }
          else
            { }
        );
      };

      home.file = {
        ".ssh/nana.pub".source = ../config/ssh/public-keys/nana.pub;
        ".ssh/hatchi.pub".source = ../config/ssh/public-keys/hatchi.pub;
        ".ssh/titan.pub".source = ../config/ssh/public-keys/titan.pub;
        ".ssh/ci-deploy.pub".source = ../config/ssh/public-keys/ci-deploy.pub;
      };

      launchd.agents.openssh-agent = lib.mkIf isDarwin {
        enable = true;
        config = {
          ProgramArguments = [
            "/bin/sh"
            "-c"
            ''rm -f "$1"; exec ${pkgs.openssh}/bin/ssh-agent -D -a "$1"''
            "openssh-agent"
            opensshAgent
          ];
          KeepAlive = true;
          RunAtLoad = true;
        };
      };

      xdg.configFile =
        if isDarwin then
          {
            "1Password/ssh/agent.toml".text = ''
              [[ssh-keys]]
              vault = "Developer"
            '';
          }
        else
          { };
    };

}
