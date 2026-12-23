{
  perSystem =
    { pkgs, ... }:
    let
      python = pkgs.python3.withPackages (ps: [
        ps.tree-sitter
        ps.tree-sitter-grammars.tree-sitter-nix
      ]);
      lint = pkgs.writeShellScriptBin "dendritic" ''
        exec ${python}/bin/python -B ${../../tests/dendritic.py} "$@"
      '';
    in
    {
      packages.dendritic = lint;
      checks.dendritic = pkgs.runCommand "dendritic" { } ''
        cp ${../../tests/dendritic.py} dendritic.py
        cp ${../../tests/test_dendritic.py} test_dendritic.py
        ${python}/bin/python -B test_dendritic.py
        ${lint}/bin/dendritic ${../.}
        touch "$out"
      '';
    };
}
