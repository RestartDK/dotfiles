{ config, pkgs, ... }:

{
  imports = [
    ../../modules/home/cobb-forwarding.nix
    ../../modules/home/dev-packages.nix
    ../../modules/home/groups.nix
    ../../modules/home/desktop/stylix.nix
    ../../modules/theme/macos-observer.nix
    ../../modules/home/ssh.nix
  ];

  # The Rex app runs the server on macOS; this adds the CLI, terminfo, the ssh
  # guard, and the tracked init.lua. flake.nix imports the Rex module.
  programs.rex = {
    enable = true;
    config = ../../config/rex/init.lua;
  };

  # Rex sessions outlive the SSH connection used to reach the server.
  # Only lend the work Mac's OpenSSH agent to Daniel's sessions on titan-2.
  launchd.agents.rex-titan-agent = {
    enable = true;
    config = {
      ProgramArguments = [
        "${pkgs.python3}/bin/python3"
        "${../../modules/home/rex-titan-agent.py}"
        "${config.home.homeDirectory}/.ssh/openssh-agent.sock"
      ];
      EnvironmentVariables.PATH = "${config.programs.rex.package}/bin:${pkgs.openssh}/bin:/usr/bin:/bin";
      KeepAlive = true;
      RunAtLoad = true;
      StandardErrorPath = "${config.home.homeDirectory}/Library/Logs/rex-titan-agent.log";
    };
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
