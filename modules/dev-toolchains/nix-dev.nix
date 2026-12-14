{
  flake.modules.homeManager.nix-dev =
    { pkgs, ... }:
    {
      home.packages = with pkgs; [
        deadnix
        statix
        actionlint
      ];
    };
}
