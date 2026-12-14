{ config, ... }:
let
  inherit (config.flake.modules) homeManager;
in
{
  # The language toolchains every development machine carries. A host that
  # wants only some of them imports those directly.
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
