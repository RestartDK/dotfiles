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

      # Only the built-in PS/2 keyboard. An empty list captures external keyboards too.
      services.kanata.keyboards.default.devices = [
        "/dev/input/by-path/platform-i8042-serio-0-event-kbd"
      ];

      my.secrets.userName = "dkumlin";
      home-manager.users.dkumlin = homeManager.dkumlin-framework;

      my.host = {
        hostName = "dkumlin-framework";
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

      # base.nix keeps the servers awake for remote setup. A laptop has to suspend
      # when the lid closes.
      systemd.sleep.settings.Sleep.AllowSuspend = lib.mkForce "yes";

      # Framework recommends power-profiles-daemon over TLP; enabling it turns off
      # the TLP default from nixos-hardware. UPower reports the battery.
      services.power-profiles-daemon.enable = true;
      services.upower.enable = true;

      zramSwap.enable = true;

      # Panel Self Refresh on the Panther Lake xe driver makes the built-in
      # panel flicker; the kernel logs "Selective fetch area calculation
      # failed in pipe A" when it misbehaves. Costs a little idle battery.
      boot.kernelParams = [ "xe.enable_psr=0" ];

      # A laptop joins networks it does not control. SSH stays reachable over
      # Tailscale (tailscale0 is a trusted interface) and closes everywhere
      # else. Nothing deploys here as root: the machine pulls its own updates,
      # so root logs in only locally, through sudo.
      services.openssh.openFirewall = false;
      services.openssh.settings.PermitRootLogin = lib.mkForce "no";
      my.host.rootAuthorizedKeys = [ ];

      # Rebuilt daily from main on GitHub. The token reference lives in
      # dotfiles-private; until it is there, a rebuild fails whenever a private
      # input moves.
      my.autoUpgrade = {
        enable = true;
        accessTokenReference = network.personalSecretReferences.autoUpgradeGithubToken or null;
      };

      security.tpm2.enable = true;
      boot.initrd.luks.devices.cryptroot.crypttabExtraOpts = [ "tpm2-device=auto" ];
      boot.loader.systemd-boot.editor = false;

      system.stateVersion = "26.05";
    };

  flake.modules.homeManager.dkumlin-framework = {
    home.username = "dkumlin";
    home.homeDirectory = "/home/dkumlin";
    home.stateVersion = "26.05";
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
