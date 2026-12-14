{
  flake.modules.homeManager.python =
    { pkgs, ... }:
    {
      programs = {
        uv.enable = true;
        poetry.enable = true;
      };
      home.packages = [ pkgs.python3 ];
    };
}
