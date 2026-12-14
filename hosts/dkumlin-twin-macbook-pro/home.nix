{ config, pkgs, ... }:

{
  imports = [
    ../../modules/home/cobb-forwarding.nix
    ../../modules/home/dev-packages.nix
    ../../modules/home/groups.nix
    ../../modules/home/desktop/stylix.nix
    ../../modules/theme/macos-observer.nix
    ../../modules/home/rex-agent-forwarding
    ../../modules/home/ssh.nix
  ];

  # The Rex app runs the server on macOS; this adds the CLI, terminfo, the ssh
  # guard, and the tracked init.lua. flake.nix imports the Rex module.
  programs.rex = {
    enable = true;
    config = ../../config/rex/init.lua;
  };

  # Only lend this Mac's OpenSSH agent to Rex sessions on the work dev host.
  my.rexAgentForwarding = {
    enable = true;
    host = "titan-2";
    agentSocket = "${config.home.homeDirectory}/.ssh/openssh-agent.sock";
    interval = 30;
  };

  home = {
    username = "danielkumlin";
    homeDirectory = "/Users/danielkumlin";
    stateVersion = "26.05";

    file."Library/Application Support/Spaceman/config.toml" = {
      source = ../../config/spaceman/config.toml;
      force = true;
    };

    packages = with pkgs; [
      esp-generate
      config.my.packages.dokploy
    ];
  };

  my.ai.profile = "personal";

  my.liveConfig = {
    enable = true;
    groups = {
      shell = true;
      git = true;
      editors = true;
      terminalTools = true;
      ghostty = true;
      agents = true;
      macos = true;
    };
  };
}
