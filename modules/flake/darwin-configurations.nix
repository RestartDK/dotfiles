# flake-parts declares `flake.nixosConfigurations` but has no option for
# nix-darwin, and an undeclared output cannot be defined from two host files.
{ lib, flake-parts-lib, ... }:
{
  options.flake = flake-parts-lib.mkSubmoduleOptions {
    darwinConfigurations = lib.mkOption {
      type = lib.types.lazyAttrsOf lib.types.raw;
      default = { };
      description = "nix-darwin configurations, one per Mac.";
    };
  };
}
