_:

# The Home Manager config every Linux host with a desktop shares: shell, git,
# editors, terminal tools, Ghostty, ssh and agents. linux-desktop.nix adds
# Daniel's own Hyprland desktop on top; linux-nixarchy.nix leaves the desktop
# to Omarchy.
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
