{
  # Linters for Nix and GitHub Actions. nixd and nixfmt are installed by the
  # neovim module, which uses them.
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
