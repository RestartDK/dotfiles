{
  config,
  inputs,
  lib,
  network,
  ...
}:

{
  imports = [
    inputs.nixos-hardware.nixosModules.framework-intel-core-ultra-series3
    inputs.disko.nixosModules.disko
    inputs.opnix.nixosModules.default
    (import ../../profiles/personal-secrets.nix { userName = "dkumlin"; })
    ./disk-layout.nix
    ./hardware-configuration.nix
    ../../modules/nixos/base.nix
    ../../modules/nixos/network.nix
    ../../modules/nixos/rex.nix
    ../../modules/nixos/private.nix
    ../../modules/nixos/secrets.nix
    ../../modules/nixos/numtide-cache.nix
    ../../modules/nixos/nixarchy.nix
    ../../modules/nixos/helium.nix
    ../../modules/nixos/ollama.nix
    ../../modules/nixos/ssh.nix
    ../../modules/nixos/tailscale.nix
    ../../modules/nixos/docker.nix
    ../../modules/nixos/apps.nix
    ../../modules/nixos/home-row-mods.nix
    ../../modules/auto-upgrade/nixos.nix
  ];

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

  # nixarchy-apply copies the Install menu's app selection into this checkout
  # as nixarchy-apps.nix; modules/nixos/nixarchy.nix imports it once tracked.
  programs.nixarchy.flake = "${config.my.host.homeDirectory}/.config/dotfiles";

  # base.nix keeps the servers awake for remote setup. A laptop has to suspend
  # when the lid closes.
  systemd.sleep.settings.Sleep.AllowSuspend = lib.mkForce "yes";

  # Framework recommends power-profiles-daemon over TLP; enabling it turns off
  # the TLP default from nixos-hardware. UPower reports the battery.
  services.power-profiles-daemon.enable = true;
  services.upower.enable = true;

  zramSwap.enable = true;

  # Rebuilt daily from main on GitHub. The token reference lives in
  # dotfiles-private; until it is there, a rebuild fails whenever a private
  # input moves.
  my.helium.enable = true;

  my.autoUpgrade = {
    enable = true;
    accessTokenReference = network.personalSecretReferences.autoUpgradeGithubToken or null;
  };

  # The TPM unlocks cryptroot at boot, so there is no passphrase prompt. The
  # passphrase stays enrolled as the fallback. Enroll the TPM once on the
  # machine after the first rebuild with this config:
  #   sudo systemd-cryptenroll --tpm2-device=auto --tpm2-pcrs=7 /dev/disk/by-partlabel/disk-system-root
  # Without Secure Boot this stops a casual thief, not someone who swaps the
  # unencrypted boot files.
  security.tpm2.enable = true;
  boot.initrd.luks.devices.cryptroot.crypttabExtraOpts = [ "tpm2-device=auto" ];
  # A boot-menu editor would let anyone append init=/bin/sh to a kernel that
  # the TPM has already unlocked the disk for.
  boot.loader.systemd-boot.editor = false;

  system.stateVersion = "26.05";
}
