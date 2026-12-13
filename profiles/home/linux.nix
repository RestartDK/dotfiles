_:

# The Home Manager config every Linux host with a desktop shares: shell, git,
# editors, terminal tools, Ghostty, ssh and agents. The desktop itself comes
# from the NixOS module the host imports, modules/nixos/hyprland.nix or
# modules/nixos/nixarchy.nix, which configures this user's side of it too.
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
