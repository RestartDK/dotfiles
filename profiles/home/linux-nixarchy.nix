{ lib, ... }:

# A Linux host whose desktop belongs to nixarchy: the shared Linux config, with
# Omarchy owning Hyprland, the bar and the theme.
{
  imports = [ ./linux.nix ];

  # Ghostty keeps Daniel's settings and takes its colours from Omarchy's
  # current theme.
  my.theme.omarchyDriven = true;

  # Omarchy's theme switcher writes btop's theme and config at runtime, so it
  # has to own those files rather than find read-only store links there.
  programs.btop.enable = lib.mkForce false;
}
