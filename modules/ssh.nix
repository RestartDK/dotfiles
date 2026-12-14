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
      titanKey = "${config.home.homeDirectory}/.ssh/${cfg.identities.titan}";
      workAgent = pkgs.writeShellApplication {
        name = "start-work-ssh-agent";
        runtimeInputs = [
          pkgs.coreutils
          pkgs.openssh
        ];
        text = builtins.readFile ./ssh/start-work-agent.sh;
      };

      # ssh-add reads the hidden dialog's answer directly over its askpass
      # pipe. The launch script never receives or stores the passphrase.
      askpass = pkgs.writeScript "work-ssh-askpass" ''
        #!/usr/bin/osascript
        return text returned of (display dialog "Unlock ${cfg.identities.titan} for Titan login and Git signing." default answer "" with hidden answer with title "Work SSH agent")
      '';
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

        # Start the loader with the agent, not from a separate socket watcher.
        launchd.agents.openssh-agent.config = {
          ProgramArguments = [
            (lib.getExe workAgent)
            socket
            githubKey
            titanKey
            (toString askpass)
          ];
          StandardErrorPath = "${config.home.homeDirectory}/Library/Logs/work-ssh-agent.log";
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
          ProgramArguments = lib.mkDefault [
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
