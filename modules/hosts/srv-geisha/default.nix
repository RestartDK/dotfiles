{
  config,
  inputs,
  lib,
  self,
  withSystem,
  ...
}:
let
  inherit (config.flake.modules) nixos;
  inherit (config.private) hosts sshPublicKeys;
  publicKey = name: lib.strings.trim (builtins.readFile sshPublicKeys.${name});
  system = "x86_64-linux";
in
{
  flake.nixosConfigurations.srv-geisha = inputs.nixpkgs.lib.nixosSystem {
    inherit system;
    modules = [
      { nixpkgs.pkgs = withSystem system ({ pkgs, ... }: pkgs); }
      nixos.srv-geisha
    ];
  };

  flake.modules.nixos.srv-geisha =
    { config, ... }:
    let
      user = config.my.host.userName;
    in
    {
      imports = [
        inputs.home-manager.nixosModules.home-manager
        nixos.host-options
        nixos.geisha-storage
        nixos.rex
      ];

      my.host = {
        hostName = "srv-geisha";
        extraGroups = [ "wheel" ];
      };
      users.users.${user} = {
        isNormalUser = true;
        inherit (config.my.host) extraGroups;
      };
      security.sudo.wheelNeedsPassword = false;
      nix.settings = {
        trusted-users = [ user ];
        experimental-features = [
          "nix-command"
          "flakes"
        ];
        auto-optimise-store = true;
        max-jobs = 2;
      };
      nix.gc = {
        automatic = true;
        dates = "weekly";
        options = "--delete-older-than 14d";
      };
      home-manager = {
        useGlobalPkgs = true;
        useUserPackages = true;
        sharedModules = [ inputs.rex.homeManagerModules.default ];
        users.${user}.home.stateVersion = "26.11";
      };

      networking = {
        usePredictableInterfaceNames = false;
        useDHCP = false;
        interfaces.eth0.useDHCP = true;
        firewall = {
          enable = true;
          checkReversePath = "loose";
          allowedTCPPorts = [
            80
            443
          ];
          allowedUDPPorts = [ 443 ];
          interfaces.tailscale0.allowedTCPPorts = [ 22 ];
        };
      };
      services.tailscale = {
        enable = true;
        openFirewall = true;
        extraSetFlags = [
          "--ssh=false"
          "--accept-routes=false"
          "--accept-dns=false"
        ];
      };

      services.journald.settings.Journal.SystemMaxUse = "512M";
      zramSwap.enable = true;
      system.stateVersion = "26.11";
    };

  perSystem =
    { pkgs, ... }:
    {
      checks = lib.optionalAttrs (pkgs.stdenv.hostPlatform.system == system) {
        srv-geisha-services-vm = pkgs.linkFarm "geisha-service-tests" {
          wasi = self.checks.${system}.srv-geisha-wasi-vm;
          secrets = self.checks.${system}.srv-geisha-secrets-vm;
          caddy = import ../../../tests/srv-geisha/caddy.nix {
            inherit pkgs;
            edge = nixos.geisha-caddy;
          };
          receiver = import ../../../tests/srv-geisha/receiver.nix {
            inherit pkgs;
            backupTools = config.server.backupTools pkgs;
            inherit (config.server) geishaInventoryCheck;
            receiver = nixos.geisha-recovery;
          };
        };
        srv-geisha-policy = import ../../../tests/srv-geisha/policy.nix {
          inherit (config.vps.srv-geisha) autoDeploy deployKey;
          inherit
            self
            pkgs
            hosts
            publicKey
            ;
        };
      };
    };
}
