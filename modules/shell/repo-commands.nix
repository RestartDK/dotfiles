{
  # repo-exec and repo-bash, which the shell and the Pi settings both call.
  flake.modules.homeManager.repo-commands =
    { pkgs, ... }:
    let
      repoCommands = pkgs.callPackage ../../packages/repo-exec { };
    in
    {
      home.packages = [ repoCommands ];
      home.file.".local/bin/repo-exec".source = "${repoCommands}/bin/repo-exec";
      home.file.".local/bin/repo-bash".source = "${repoCommands}/bin/repo-bash";

    };
}
