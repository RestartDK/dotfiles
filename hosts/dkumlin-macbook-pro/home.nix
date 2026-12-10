{ ... }:

{
  imports = [
    ../../modules/home/dev-packages.nix
    ../../modules/home/groups.nix
    ../../modules/home/desktop/stylix.nix
    ../../modules/theme/macos-observer.nix
    ../../modules/home/ssh.nix
  ];

  programs.rex = {
    enable = true;
    config = ../../config/rex/init.lua;
  };

  home.username = "danielkumlin";
  home.homeDirectory = "/Users/danielkumlin";
  home.stateVersion = "26.05";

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
