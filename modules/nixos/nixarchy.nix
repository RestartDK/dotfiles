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
    inputs.nixarchy.nixosModules.nixarchy
  ]
  ++ lib.optional (builtins.pathExists appSelection) appSelection;

  # nixarchy owns the whole desktop on this host: Hyprland, the Omarchy shell,
  # theming, and its own login screen.
  programs.nixarchy = {
    enable = true;
    inherit user;
  };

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
    imports = [ inputs.nixarchy.homeManagerModules.nixarchy ];
    programs.nixarchy.enable = true;
  };
}
