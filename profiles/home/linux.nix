_:

{
  imports = [
    ../../modules/home/dev-packages.nix
    ../../modules/home/groups.nix
    ../../modules/home/ssh.nix
  ];

  my.liveConfig = {
    enable = true;
    groups = {
      shell = true;
      git = true;
      editors = true;
      terminalTools = true;
      ghostty = true;
      agents = true;
    };
  };
}
