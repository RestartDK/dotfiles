{ dotfilesInputs, pkgs, ... }:

{
  imports = [
    ../../modules/home/cobb-forwarding.nix
    ../../modules/home/dev-packages.nix
    ../../modules/home/groups.nix
    ../../modules/home/desktop/stylix.nix
    ../../modules/theme/macos-observer.nix
    ../../modules/home/ssh.nix
    dotfilesInputs.rex.homeManagerModules.default
  ];

  # The Rex app runs the server on macOS; this adds the CLI, terminfo, the ssh
  # guard, and the tracked init.lua.
  programs.rex = {
    enable = true;
    config = ../../config/rex/init.lua;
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
      dotfilesInputs.self.packages.${pkgs.stdenv.hostPlatform.system}.dokploy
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
      multiplexer = true;
      agents = true;
      macos = true;
    };
  };
}
