{
  config,
  inputs,
  lib,
  ...
}:

let
  user = config.my.host.userName;
  # nixarchy-apply copies the menu's app selection here. It only exists after
  # the first apply, and the flake has to track it before a rebuild sees it.
  appSelection = ../../nixarchy-apps.nix;
in
{
  imports = [
    ./host-options.nix
    inputs.nixarchy.nixosModules.nixarchy
  ]
  ++ lib.optional (builtins.pathExists appSelection) appSelection;

  my.desktop = "nixarchy";

  # nixarchy owns the whole desktop on this host: Hyprland, the Omarchy shell,
  # theming, and its own login screen.
  programs.nixarchy = {
    enable = true;
    inherit user;

    # nixarchy already provides audio, Bluetooth, printing, Avahi, udisks2 and
    # the fonts. These are the apps from its Install menu this host keeps.
    apps = {
      _1password.enable = true;
      steam.enable = true;
    };

    # Dictation is Hex, below, as on the Macs.
    voice.enable = true;
  };

  # The 1Password CLI and browser integration ask the GUI over polkit.
  programs._1password.enable = true;
  programs._1password-gui.polkitPolicyOwners = [ user ];

  home-manager.users.${user} = {
    imports = [
      inputs.nixarchy.homeManagerModules.nixarchy
      inputs.hex.homeManagerModules.hex
    ];
    programs.nixarchy = {
      enable = true;
      defaultPlugins.herdr = false;
    };
    # Omarchy themes the apps at runtime. Ghostty keeps Daniel's settings and
    # font and reads the current theme's colours, which Omarchy rewrites on
    # every switch; the leading ? lets Ghostty start before the first one.
    my.theme.fromDesktop = true;
    programs.ghostty.settings.config-file = "?~/.local/state/omarchy/current/theme/ghostty.conf";
    # Omarchy's theme switcher writes btop's theme and config at runtime, so
    # it has to own those files rather than find read-only store links there.
    programs.btop.enable = lib.mkForce false;
    # Hex, as on the Macs. Hyprland's GlobalShortcuts portal binds the
    # shortcut and wtype pastes, so it needs no input group or udev rules.
    programs.hex = {
      enable = true;
      autostart = true;
      installModel = true;
    };
  };
}
