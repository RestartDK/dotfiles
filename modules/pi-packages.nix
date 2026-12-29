let
  piPackageNames = import ../packages/pi-package-names.nix;
in
{
  perSystem =
    {
      lib,
      pkgs,
      ...
    }:
    {
      localPackages = lib.genAttrs piPackageNames (
        name: pkgs.callPackage (../packages + "/${name}/package.nix") { }
      );

      checks.pi-vim =
        pkgs.runCommand "pi-vim-tests"
          {
            nativeBuildInputs = [ pkgs.bun ];
          }
          ''
            export HOME=$TMPDIR
            bun test ${../config/pi/agent/extensions/pi-vim} ${../config/pi/agent/extensions/pi-ultrafast}
            touch $out
          '';
    };
}
