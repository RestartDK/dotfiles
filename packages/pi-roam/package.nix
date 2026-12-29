{
  coreutils,
  curl,
  fetchurl,
  jq,
  lib,
  libxml2,
  nix,
  stdenvNoCC,
  undmg,
  writeShellApplication,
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

  passthru.updateScript = lib.getExe (writeShellApplication {
    name = "update-pi-roam";
    runtimeInputs = [
      coreutils
      curl
      jq
      libxml2
      nix
    ];
    text = builtins.readFile ./update.sh;
  });

  meta = {
    description = "Desktop client for Pi Roam";
    homepage = "https://pi.dev/roam";
    platforms = [ "aarch64-darwin" ];
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
  };
}
