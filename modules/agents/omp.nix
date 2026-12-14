{ config, ... }:
let
  inherit (config.flake.modules) homeManager;
in
{
  # The extension only. Cobb provides its own OMP launcher, so the portable
  # profile imports this without `omp-cli`.
  flake.modules.homeManager.omp = _: {
    home.file.".omp/agent/extensions/rex-title.ts" = {
      source = ../../config/omp/agent/extensions/rex-title.ts;
      force = true;
    };
  };

  flake.modules.homeManager.omp-cli =
    { config, ... }:
    {
      imports = [ homeManager.omp ];
      home.packages = [ config.my.packages.omp ];
    };
}
