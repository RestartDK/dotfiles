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
  privateValues = config.private;
in
{
  flake.modules.nixos.srv-hatchi =
    { ... }:
    {
      imports = [
        nixos.srv-hatchi-cache
        nixos.srv-hatchi-credentials
        nixos.srv-hatchi-foundation
        nixos.srv-hatchi-options
        nixos.srv-hatchi-secrets
        nixos.srv-hatchi-edge
        nixos.srv-hatchi-storage
        nixos.srv-hatchi-iot-link
        nixos.srv-hatchi-dashboard
        nixos.srv-hatchi-hermes
        nixos.srv-hatchi-books
        nixos.srv-hatchi-media
        nixos.srv-hatchi-miniflux
        nixos.srv-hatchi-nextcloud
        nixos.srv-hatchi-couchdb
        nixos.srv-hatchi-monitoring
        nixos.srv-hatchi-remote-nana
        nixos.srv-hatchi-home-assistant
        nixos.srv-hatchi-matter-server
        nixos.srv-hatchi-runner
      ];
    };

  flake.nixosModules.srv-hatchi = nixos.srv-hatchi;

  flake.nixosConfigurations.srv-hatchi = inputs.nixpkgs.lib.nixosSystem {
    system = "x86_64-linux";
    modules = [
      { nixpkgs.pkgs = withSystem "x86_64-linux" ({ pkgs, ... }: pkgs); }
      nixos.srv-hatchi
      (import ./_physical-platform.nix { inherit inputs; })
      nixos.srv-hatchi-production
    ];
  };

  perSystem =
    { pkgs, system, ... }:
    {
      checks = {
        srv-hatchi-policy = import ../../../tests/srv-hatchi/policy.nix {
          inherit pkgs self inputs;
        };
      }
      // lib.optionalAttrs (system == "x86_64-linux") {
        srv-hatchi-services = import ../../../tests/srv-hatchi/services.nix {
          inherit pkgs self inputs;
        };
        srv-hatchi-hermes = import ../../../tests/srv-hatchi/hermes.nix {
          inherit pkgs self privateValues;
        };
        srv-hatchi-onepassword = import ../../../tests/srv-hatchi/onepassword.nix {
          inherit pkgs self inputs;
        };
      };
    };
}
