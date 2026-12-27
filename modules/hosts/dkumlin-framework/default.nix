{ config, inputs, ... }:
let
  inherit (config.flake.modules) nixos homeManager generic;
  selection = ../../../hosts/dkumlin-framework/nixarchy-apps.nix;
  network = config.private;
in
{
  flake.modules.nixos.dkumlin-framework =
    {
      config,
      lib,
      ...
    }:

    {
      imports = [
        inputs.nixos-hardware.nixosModules.framework-intel-core-ultra-series3
        inputs.disko.nixosModules.disko
        inputs.opnix.nixosModules.default
        generic.personal-secrets
        nixos.dkumlin-framework-disk-layout
        ./_hardware-configuration.nix
        nixos.base
        nixos.network
        nixos.linux-desktop
        nixos.home-row-mods
        nixos.private
        nixos.secrets-token-check
        nixos.numtide-cache
        nixos.ssh
        nixos.tailscale
        nixos.docker
        nixos.auto-upgrade
      ]
      ++ lib.optional (builtins.pathExists selection) selection;

      services.kanata.keyboards.default.devices = [
        "/dev/input/by-path/platform-i8042-serio-0-event-kbd"
      ];

      my.secrets.userName = "dkumlin";
      home-manager.users.dkumlin = homeManager.dkumlin-framework;

      my.host = {
        hostName = "dkumlin-framework";
        fleet.enable = true;
        userName = "dkumlin";
        uid = 1000;
        homeDirectory = "/home/dkumlin";
      };

      my.secrets.keys.homelabSshKey = {
        reference = network.personalSecretReferences.homelabSshKey;
        path = "/run/onepassword-ssh/id_ed25519";
      };

      my.secrets.keys.mangyApiKey = {
        reference = network.personalSecretReferences.mangyApiKey;
        path = "${config.my.host.homeDirectory}/.opnix-mangy-api-key";
      };

      services.onepassword-secrets.systemdIntegration.enable = false;

      systemd.sleep.settings.Sleep.AllowSuspend = lib.mkForce "yes";

      services.ollama.environmentVariables.OLLAMA_IGPU_ENABLE = "1";

      services.power-profiles-daemon.enable = true;
      services.upower.enable = true;

      zramSwap.enable = true;

      boot.kernelParams = [ "xe.enable_psr=0" ];

      services.openssh.openFirewall = false;
      services.openssh.settings.PermitRootLogin = lib.mkForce "no";
      my.host.rootAuthorizedKeys = [ ];

      my.autoUpgrade.enable = true;

      security.tpm2.enable = true;
      boot.initrd.luks.devices.cryptroot.crypttabExtraOpts = [ "tpm2-device=auto" ];
      boot.loader.systemd-boot.editor = false;

      system.stateVersion = "26.05";
    };

  flake.modules.homeManager.dkumlin-framework = {
    home.username = "dkumlin";
    home.homeDirectory = "/home/dkumlin";
    home.stateVersion = "26.05";

    xdg.configFile."hypr/host_input.lua".source = ../../../config/hypr/host_input.lua;
  };

  flake.nixosConfigurations.dkumlin-framework = inputs.nixpkgs-unstable.lib.nixosSystem {
    system = "x86_64-linux";
    modules = [
      nixos.dkumlin-framework
      inputs.home-manager-unstable.nixosModules.home-manager
      generic.home-manager
    ];
  };
}
