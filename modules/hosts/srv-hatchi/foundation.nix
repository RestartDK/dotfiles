{ config, inputs, ... }:
let
  inherit (config.flake.modules) nixos homeManager;
  inherit (config.private) sshPublicKeys;
in
{
  hatchi.credentialNames = [ "homelabSshKey" ];

  flake.modules.nixos.srv-hatchi =
    {
      config,
      lib,
      network,
      pkgs,
      ...
    }:
    let
      hatchiPublicKey = lib.strings.trim (builtins.readFile sshPublicKeys.hatchi);
      homelabSshPublicKey = lib.strings.trim (builtins.readFile sshPublicKeys.homelab);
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
        fleet = {
          enable = true;
          alias = "hatchi";
        };
        uid = 1000;
        extraGroups = [ "wheel" ];
      };
      services.onepassword-secrets.secrets.homelabSshKey =
        lib.mkIf (config.my.hatchi.onepassword.references.homelabSshKey != null)
          {
            path = "/run/onepassword-ssh/id_ed25519";
            owner = config.my.host.userName;
            group = "users";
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
        "1.0.0.1"
      ];
      services.openssh.openFirewall = false;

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

      };

      zramSwap.enable = true;
      system.stateVersion = "26.05";
    };
}
