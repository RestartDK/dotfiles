{
  config,
  inputs,
  lib,
  self,
  ...
}:
let
  inherit (config.flake.modules) nixos homeManager generic;
  network = config.private;
in
{
  flake.modules.nixos.srv-nana =
    {
      config,
      ...
    }:

    {
      imports = [
        nixos.srv-nana-cache
        inputs.opnix.nixosModules.default
        generic.personal-secrets
        ./_hardware-configuration.nix
        nixos.base
        nixos.network
        nixos.rex
        nixos.private
        nixos.deploy
        nixos.secrets-token-check
        nixos.numtide-cache
        nixos.nixarchy
        nixos.steam
        nixos.ssh
        nixos.tailscale
        nixos.docker
        nixos.apps
        nixos.nvidia
      ];

      my.secrets.userName = "dkumlin";
      home-manager.users.dkumlin = homeManager.srv-nana;

      my.host = {
        hostName = "srv-nana";
        userName = "dkumlin";
        uid = 1000;
        homeDirectory = "/home/dkumlin";
      };

      users.users.dkumlin = {
        linger = true;
        openssh.authorizedKeys.keyFiles = [
          ../../../config/ssh/public-keys/nana.pub
          ../../../config/ssh/public-keys/homelab-ssh.pub
        ];
      };

      my.secrets.keys.homelabSshKey = {
        reference = network.personalSecretReferences.homelabSshKey;
        path = "/run/onepassword-ssh/id_ed25519";
      };

      my.secrets.keys.mangyApiKey = {
        reference = network.personalSecretReferences.mangyApiKey;
        path = "${config.my.host.homeDirectory}/.opnix-mangy-api-key";
      };

      boot.loader.grub = {
        enable = true;
        devices = [ "/dev/nvme0n1" ];
      };

      networking.interfaces.enp6s0.wakeOnLan = {
        enable = true;
        policy = [ "magic" ];
      };
      # Reapply magic-packet wake when NetworkManager activates the wired profile.
      networking.networkmanager.settings.connection-nana = {
        match-device = "interface-name:enp6s0";
        "ethernet.wake-on-lan" = 64;
      };

      programs.nixarchy.flake = "${config.my.host.homeDirectory}/.config/dotfiles";

      services.displayManager.autoLogin = {
        enable = true;
        user = config.my.host.userName;
      };

      services.onepassword-secrets.systemdIntegration.enable = false;

      system.stateVersion = "26.05";
    };

  flake.modules.homeManager.srv-nana = {
    imports = [
      homeManager.linux-home
      homeManager.hex
    ];

    home.username = "dkumlin";
    home.homeDirectory = "/home/dkumlin";
    home.stateVersion = "26.05";
  };

  flake.nixosConfigurations.srv-nana = inputs.nixpkgs-unstable.lib.nixosSystem {
    system = "x86_64-linux";
    modules = [
      nixos.srv-nana
      inputs.home-manager-unstable.nixosModules.home-manager
      generic.home-manager
    ];
  };

  perSystem =
    { pkgs, system, ... }:
    {
      checks = lib.optionalAttrs (system == "x86_64-linux") {
        srv-nana-policy = import ../../../tests/srv-nana/policy.nix {
          inherit pkgs self;
        };
      };
    };
}
