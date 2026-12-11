{
  lib,
  stdenvNoCC,
  fetchurl,
}:

let
  version = "0.4.0";

  targets = {
    aarch64-darwin = {
      asset = "gh-projections-darwin-arm64";
      hash = "sha256-jt8zW08Am0JWHJ3VG9kdgSbR5r/mZvtGgLcNv72XW4Q=";
    };
    x86_64-linux = {
      asset = "gh-projections-linux-amd64";
      hash = "sha256-Mo1wNhvxM2f3fLNkgHbRJE1tYKWp8Vv2teN20xJHkns=";
    };
  };

  target =
    targets.${stdenvNoCC.hostPlatform.system}
      or (throw "projections has no prebuilt binary for ${stdenvNoCC.hostPlatform.system}");
in
stdenvNoCC.mkDerivation {
  pname = "projections";
  inherit version;

  src = fetchurl {
    url = "https://github.com/githubnext/projections/releases/download/v${version}/${target.asset}";
    inherit (target) hash;
  };

  dontUnpack = true;
  dontConfigure = true;
  dontBuild = true;
  dontStrip = true;

  installPhase = ''
    runHook preInstall

    install -Dm755 "$src" "$out/bin/projections"

    runHook postInstall
  '';

  meta = {
    description = "Map the systems in a codebase and show how a change reshapes them";
    homepage = "https://github.com/githubnext/projections";
    license = lib.licenses.mit;
    mainProgram = "projections";
    platforms = lib.attrNames targets;
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
  };
}
