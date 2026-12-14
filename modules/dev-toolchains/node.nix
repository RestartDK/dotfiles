{
  flake.modules.homeManager.node =
    { pkgs, ... }:
    {
      programs.bun.enable = true;
      home.packages = [
        pkgs.nodejs
        pkgs.pnpm
      ];
    };
}
