{
  config,
  inputs,
  lib,
  pkgs,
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

    # Ollama on the Intel iGPU through Vulkan; `auto` only detects NVIDIA and
    # AMD, and refuses to build on anything else. No agents: nixarchy would
    # merge its provider into pi's models.json and opencode.json, which Home
    # Manager links read-only from config/.
    localAi = {
      enable = true;
      acceleration = "vulkan";
      agents = [ ];
    };

    # Dictation is Hex, below. nixarchy's own `dictation.enable` means
    # Voxtype, whose Home Manager service only exists after release-26.05.
    voice.enable = true;

    # A daily timer rebuilds this machine from main on GitHub, so it follows
    # the input bumps merged there. Anything applied with `traitor re` from an
    # unmerged branch is replaced at the next run.
    fleet = {
      enable = true;
      url = "github:RestartDK/dotfiles";
    };
  };

  # Helium is the browser here; it is not in nixpkgs or nixarchy's menu, so it
  # comes from packages/helium.
  environment.systemPackages = [ inputs.self.packages.${pkgs.stdenv.hostPlatform.system}.helium ];
  xdg.mime.defaultApplications = lib.genAttrs [
    "text/html"
    "x-scheme-handler/http"
    "x-scheme-handler/https"
  ] (_: "helium.desktop");

  # The 1Password CLI and browser integration ask the GUI over polkit.
  programs._1password.enable = true;
  programs._1password-gui.polkitPolicyOwners = [ user ];

  # nixos-26.05 lacks the picker Hyprland's portal opens for screen sharing,
  # which leaves sharing broken in every app. Take it from nixarchy's nixpkgs.
  nixpkgs.overlays = [
    (_final: prev: {
      inherit (inputs.nixarchy.inputs.nixpkgs.legacyPackages.${prev.stdenv.hostPlatform.system})
        hyprland-preview-share-picker
        ;
    })
  ];

  home-manager.users.${user} = {
    imports = [
      inputs.nixarchy.homeManagerModules.nixarchy
      inputs.hex.homeManagerModules.hex
    ];
    programs.nixarchy = {
      enable = true;
      defaultPlugins.herdr = false;
    };
    # Ghostty keeps Daniel's settings and takes its colours from Omarchy's
    # current theme.
    my.theme.omarchyDriven = true;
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
