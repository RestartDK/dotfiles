{ config, ... }:
let
  inherit (config.flake.modules) homeManager;
in
{
  flake.modules.homeManager.dev-toolchains = {
    imports = [
      homeManager.go
      homeManager.node
      homeManager.nix-dev
      homeManager.python
      homeManager.rust
      homeManager.tlaplus
    ];
  };
}
