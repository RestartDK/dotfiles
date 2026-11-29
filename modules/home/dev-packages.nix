{
  dotfilesInputs,
  network,
  pkgs,
  ...
}:

{
  xdg.enable = true;

  # traitor (bin/traitor) rides here rather than in dev-package-list.nix, so the
  # fleet hosts get it and the exported portable profile does not.
  home.packages =
    import ./dev-package-list.nix {
      inherit pkgs;
      inputs = dotfilesInputs;
    }
    ++ [ dotfilesInputs.self.packages.${pkgs.stdenv.hostPlatform.system}.traitor ];

  programs.git = {
    enable = true;
    ignores = [ "**/.claude/settings.local.json" ];
    settings = {
      core.hooksPath = "${../../config/git/hooks}";
      user = {
        name = network.fullName;
        email = network.workEmail;
      };
      credential = {
        "https://github.com".helper = "!gh auth git-credential";
        "https://gist.github.com".helper = "!gh auth git-credential";
      };
    };
  };
}
