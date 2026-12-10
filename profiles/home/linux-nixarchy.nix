{ config, lib, ... }:

# Home Manager profile for a Linux host whose desktop belongs to nixarchy.
# It carries Daniel's shell, editor, git and agent config, and leaves the
# desktop (Hyprland, bar, terminal and app theming) to Omarchy.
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
      agents = true;
    };
  };

  # Omarchy themes btop and starship at runtime, so it has to own their
  # config files rather than find read-only store links there.
  programs.btop.enable = lib.mkForce false;
  home.file."${config.programs.starship.configPath}".enable = lib.mkForce false;
}
