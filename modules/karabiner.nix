{ inputs, ... }:
{
  flake.modules.homeManager.karabiner = {
    imports = [ inputs.karabiner.homeManagerModules.default ];
    programs.karabiner = import ../config/karabiner inputs.karabiner.lib // {
      enable = true;
    };
  };
}
