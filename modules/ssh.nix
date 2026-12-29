{ config, ... }:
let
  inherit (config.private) sshPublicKeys;
in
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
      # services.openssh.openFirewall (on by default) opens port 22; a host
      # that wants SSH only over Tailscale turns it off.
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
      # OpenSSH receives the hidden answer directly over its askpass pipe.
      askpass = pkgs.writeScript "work-ssh-askpass" ''
        #!/usr/bin/osascript
        return text returned of (display dialog "Unlock ${cfg.identities.titan} for Titan login and Git signing." default answer "" with hidden answer with title "Work SSH agent")
      '';
    in
    {
      options.my.workSSH = {
        rexHost = lib.mkOption {
          type = lib.types.strMatching "[a-zA-Z0-9][a-zA-Z0-9._-]*";
          description = "Trusted SSH alias whose Rex sessions may use the work agent.";
        };
        identities.github = identity "GitHub authentication";
        identities.titan = identity "Titan login and commit signing";
      };

      config = {
        assertions = [
          {
            assertion = pkgs.stdenv.hostPlatform.isDarwin && config.programs.rex.enable;
            message = "work-ssh requires macOS and programs.rex.enable.";
          }
        ];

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

        launchd.agents.openssh-agent.config = {
          EnvironmentVariables.PATH =
            lib.makeBinPath [
              config.programs.rex.package
              pkgs.openssh
            ]
            + ":/usr/bin:/bin:/usr/sbin:/sbin";
          ProgramArguments = [
            (lib.getExe config.programs.rex.package)
            "do"
            "--all"
            "${./ssh/agent.lua}"
            "--args"
            (builtins.toJSON {
              inherit socket githubKey titanKey;
              askpass = toString askpass;
              script = "${./ssh/agent.lua}";
              server = "ssh://${cfg.rexHost}";
            })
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
      inherit (network.hosts) geisha;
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
      # Keep the host identity stable when the LAN match changes HostName.
      pinnedHost = name: {
        HostKeyAlias = "srv-${name}";
        StrictHostKeyChecking = "yes";
        UserKnownHostsFile = "~/.ssh/${name}_known_hosts";
      };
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
          // pinnedHost "nana"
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
          // pinnedHost "hatchi"
          // agentIdentities [
            "~/.ssh/hatchi.pub"
            "~/.ssh/ci-deploy.pub"
          ]
          // fleetIdentity;

          geisha = {
            header = "Host geisha srv-geisha";
            HostName = geisha.tailnet;
            User = "dkumlin";
            StrictHostKeyChecking = "yes";
            UserKnownHostsFile = "~/.ssh/geisha_known_hosts";
          }
          // agentIdentities [ "~/.ssh/geisha.pub" ]
          // fleetIdentity;

          dkumlin-framework = {
            User = "dkumlin";
          }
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
        ".ssh/nana.pub".source = sshPublicKeys.nana;
        ".ssh/hatchi.pub".source = sshPublicKeys.hatchi;
        ".ssh/geisha.pub".source = sshPublicKeys.geisha;
        ".ssh/nana_known_hosts".source = ../config/ssh/known_hosts/srv-nana;
        ".ssh/hatchi_known_hosts".source = ../config/ssh/known_hosts/srv-hatchi;
        ".ssh/geisha_known_hosts".text = "${geisha.tailnet} ${geisha.sshHostKey}\n";
        ".ssh/titan.pub".source = sshPublicKeys.titan;
        ".ssh/ci-deploy.pub".source = sshPublicKeys.ciDeploy;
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
