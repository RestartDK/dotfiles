{
  config ? { },
  lib,
  pkgs,
  network,
  ...
}:

let
  isDarwin = pkgs.stdenv.hostPlatform.isDarwin;
  onePasswordAgent = "~/Library/Group Containers/2BUA8C4S2C.com.1password/t/agent.sock";
  # Plain OpenSSH agent for keys 1Password cannot hold, such as the
  # post-quantum ssh-mldsa44-ed25519 key the titan hosts require.
  opensshAgentSocket = "${config.home.homeDirectory}/.ssh/openssh-agent.sock";
  onePasswordAgentPath = "${config.home.homeDirectory}/Library/Group Containers/2BUA8C4S2C.com.1password/t/agent.sock";
  # titan hosts: log in with the post-quantum ssh-mldsa44-ed25519 key, which
  # 1Password cannot hold. It comes from the plain OpenSSH agent; the first
  # connection asks for its passphrase and AddKeysToAgent keeps it there.
  # The forwarded agent stays 1Password, because git on the titan hosts signs
  # commits with the ed25519 "titan" key that lives only in 1Password.
  titanAuth =
    if isDarwin then
      {
        IdentityAgent = "\"${opensshAgentSocket}\"";
        IdentityFile = "~/.ssh/id_mldsa44_ed25519";
        IdentitiesOnly = true;
        AddKeysToAgent = true;
        ForwardAgent = "\"${onePasswordAgentPath}\"";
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
    # OpenSSH 10.6+ is needed for ssh-mldsa44-ed25519 keys (the post-quantum
    # key type titan-2 requires). macOS ships an older ssh in /usr/bin, and the
    # per-user Home Manager profile comes before it on PATH.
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
            IdentityAgent = "\"${onePasswordAgent}\"";
          };
        }
      else
        { }
    );
  };

  home.file = {
    ".ssh/nana.pub".source = ../../config/ssh/public-keys/nana.pub;
    ".ssh/hatchi.pub".source = ../../config/ssh/public-keys/hatchi.pub;
    ".ssh/titan.pub".source = ../../config/ssh/public-keys/titan.pub;
    ".ssh/ci-deploy.pub".source = ../../config/ssh/public-keys/ci-deploy.pub;
  };

  launchd.agents.openssh-agent = lib.mkIf isDarwin {
    enable = true;
    config = {
      # ssh-agent refuses to bind over a stale socket left by a crash.
      ProgramArguments = [
        "/bin/sh"
        "-c"
        ''rm -f "$1"; exec ${pkgs.openssh}/bin/ssh-agent -D -a "$1"''
        "openssh-agent"
        opensshAgentSocket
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
}
