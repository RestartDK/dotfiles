{ config, inputs, ... }:
let
  inherit (config.flake.modules) nixos homeManager;
in
{
  flake.modules.nixos.srv-hatchi-foundation =
    {
      config,
      lib,
      network,
      pkgs,
      ...
    }:
    let
      hatchiPublicKey = lib.strings.trim (builtins.readFile ../../../config/ssh/public-keys/hatchi.pub);
      homelabSshPublicKey = lib.strings.trim (
        builtins.readFile ../../../config/ssh/public-keys/homelab-ssh.pub
      );
    in
    {
      imports = [
        inputs.home-manager.nixosModules.home-manager
        nixos.host-options
        nixos.network
        nixos.rex
        nixos.private
        nixos.deploy
        nixos.ssh
        nixos.numtide-cache
      ];
      my.host = {
        hostName = "srv-hatchi";
        uid = 1000;
        extraGroups = [ "wheel" ];
      };
      programs.zsh.enable = true;
      users.users.${config.my.host.userName} = {
        isNormalUser = true;
        inherit (config.my.host) extraGroups uid;
        home = config.my.host.homeDirectory;
        shell = pkgs.zsh;
        openssh.authorizedKeys.keys = config.my.host.authorizedKeys ++ [
          hatchiPublicKey
          homelabSshPublicKey
        ];
      };
      home-manager = {
        useGlobalPkgs = true;
        useUserPackages = true;
        backupFileExtension = "hm-backup";
        extraSpecialArgs = { inherit network; };
        sharedModules = [
          homeManager.packages
          inputs.rex.homeManagerModules.default
        ];
        users.${config.my.host.userName} = homeManager.srv-hatchi;
      };
      users.users.root.openssh.authorizedKeys.keys = config.my.host.rootAuthorizedKeys ++ [
        hatchiPublicKey
      ];
      networking.nameservers = [
        "1.1.1.1"
        "9.9.9.9"
      ];
      services.openssh.openFirewall = false;
      services.tailscale = {
        enable = true;
        package =
          inputs.llm-agents.inputs.nixpkgs.legacyPackages.${pkgs.stdenv.hostPlatform.system}.tailscale;
        openFirewall = false;
        extraSetFlags = [
          "--netfilter-mode=off"
        ]
        ++ lib.optional (config.my.network != null) "--advertise-routes=${config.my.network.dnsAnswer}/32";
      };
      virtualisation.docker.enable = false;
      virtualisation.podman.enable = false;
      services.cockpit.enable = false;
      environment.systemPackages = [
        pkgs.curl
        pkgs.jq
      ];
      nix = {
        settings = {
          auto-optimise-store = true;
          experimental-features = [
            "nix-command"
            "flakes"
          ];
        };
        gc = {
          automatic = true;
          dates = "weekly";
          options = "--delete-older-than 14d";
        };
      };
      services = {
        fstrim.enable = true;
        journald.settings.Journal.SystemMaxUse = "2G";
        logind.settings.Login = {
          HandleLidSwitch = "ignore";
          HandleLidSwitchDocked = "ignore";
          HandleLidSwitchExternalPower = "ignore";
        };
      };
      systemd.sleep.settings.Sleep = {
        AllowSuspend = "no";
        AllowHibernation = "no";
        AllowHybridSleep = "no";
        AllowSuspendThenHibernate = "no";
      };
      zramSwap.enable = true;
      system.stateVersion = "26.05";
    };

}
