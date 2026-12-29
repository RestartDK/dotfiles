{
  fetchurl,
  lib,
  stdenvNoCC,
  undmg,
}:
let
  release = builtins.fromJSON (builtins.readFile ./release.json);
in
stdenvNoCC.mkDerivation {
  pname = "pi-roam";
  inherit (release) version;

  src = fetchurl { inherit (release) url hash; };
  nativeBuildInputs = [ undmg ];
  sourceRoot = ".";
  dontBuild = true;
  # Rewriting Mach-O binaries invalidates Earendil's signature.
  dontFixup = true;

  installPhase = ''
    runHook preInstall
    mkdir -p "$out/Applications"
    cp -R "Pi Roam.app" "$out/Applications/"
    runHook postInstall
  '';

  meta = {
    description = "Desktop client for Pi Roam";
    homepage = "https://pi.dev/roam";
    platforms = [ "aarch64-darwin" ];
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
  };
}
