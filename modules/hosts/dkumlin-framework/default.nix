{ config, inputs, ... }:
let
  inherit (config.flake.modules) nixos homeManager generic;
  network = config.private;
in
{
  flake.modules.nixos.dkumlin-framework =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      backgrounds = pkgs.fetchFromGitHub {
        owner = "omacom";
        repo = "omarchy-themes-backgrounds";
        tag = "v2026.12.01";
        hash = "sha256-L21F5bg6/A1Fjy1yEtdoakQRO3EXQ7zpgr0lPMR8LNg=";
      };
    in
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
        nixos.rex
        nixos.private
        nixos.secrets-token-check
        nixos.numtide-cache
        nixos.nixarchy
        nixos.nixarchy-voice
        nixos.steam
        nixos.helium
        nixos.ollama
        nixos.ssh
        nixos.tailscale
        nixos.docker
        nixos.apps
        nixos.home-row-mods
        nixos.auto-upgrade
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

      programs.nixarchy.flake = "${config.my.host.homeDirectory}/.config/dotfiles";

      # Omarchy ships stills separately. Mirror its package layout for omarchy-theme-set.
      environment.sessionVariables.OMARCHY_PACKAGED_THEMES_PATH =
        pkgs.runCommandLocal "omarchy-packaged-themes" { }
          ''
            for dir in ${backgrounds}/*/; do
              theme=$(basename "$dir")
              mkdir -p "$out/$theme"
              ln -s "$dir" "$out/$theme/backgrounds"
            done
          '';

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
      my.helium.enable = true;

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
    imports = [
      homeManager.linux-home
      homeManager.hex
    ];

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
