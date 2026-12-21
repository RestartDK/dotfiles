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
      # Both keys are administrator credentials. No CI user or fleet deploy key.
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
      # Keep OpenSSH and its pinned host key, not Tailscale SSH. Reuse the
      # existing machine state so clients and ACLs keep the same identity.
      services.tailscale = {
        enable = true;
        openFirewall = true;
        extraSetFlags = [
          "--ssh=false"
          "--accept-routes=false"
          "--accept-dns=false"
        ];
      };

      # Caddy obtains and renews certificates for named app virtual hosts.
      # Don't request a certificate or publish a catch-all site on the bare host.
      services.caddy = {
        enable = true;
        globalConfig = ''
          admin off
          servers {
            protocols h1 h2 h3
          }
        '';
        enableReload = false;
        virtualHosts."http://localhost:9080" = {
          listenAddresses = [ "127.0.0.1" ];
          logFormat = null;
          extraConfig = ''
            respond /healthz 200
            respond 404
          '';
        };
      };
      services.journald.settings.Journal.SystemMaxUse = "512M";
      zramSwap.enable = true;
      system.stateVersion = "26.11";
    };

  perSystem =
    { pkgs, ... }:
    {
      checks = lib.optionalAttrs (pkgs.stdenv.hostPlatform.system == system) {
        srv-geisha-policy = import ../../../tests/srv-geisha/policy.nix {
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
