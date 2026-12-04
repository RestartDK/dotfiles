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

  # Forwards titan-2's Rex socket to ~/.ssh/rex-titan-2.sock, which
  # config/rex/init.lua uses as titan-2's endpoint. ssh exits when the
  # connection drops, and launchd starts it again.
  launchd.agents.rex-titan-2-tunnel = {
    enable = true;
    config = {
      ProgramArguments = [
        "${pkgs.openssh}/bin/ssh"
        "-N"
        "-o"
        "BatchMode=yes"
        "-o"
        "ExitOnForwardFailure=yes"
        "-o"
        "StreamLocalBindUnlink=yes"
        "-o"
        "ServerAliveInterval=15"
        "-o"
        "ServerAliveCountMax=3"
        "-L"
        "${config.home.homeDirectory}/.ssh/rex-titan-2.sock:/run/user/1006/rex/server.sock"
        "titan-2"
      ];
      KeepAlive = true;
      RunAtLoad = true;
      ThrottleInterval = 15;
      StandardErrorPath = "${config.home.homeDirectory}/Library/Logs/rex-titan-2-tunnel.log";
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
