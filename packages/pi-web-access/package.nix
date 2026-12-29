{
  buildNpmPackage,
  coreutils,
  fetchurl,
  gnutar,
  jq,
  lib,
  nix-update,
  nodejs,
  writeShellApplication,
}:

buildNpmPackage (finalAttrs: {
  pname = "pi-web-access";
  version = "0.48.0";

  src = fetchurl {
    url = "https://registry.npmjs.org/pi-web-access/-/pi-web-access-${finalAttrs.version}.tgz";
    hash = "sha256-De0UuQ7E6FDA6fjRld/iV04/YxvdC43M85OgsbmNboo=";
  };

  postPatch = ''
    cp ${./package-lock.json} package-lock.json
    ${lib.getExe jq} 'del(.devDependencies)' package.json > package.json.tmp
    mv package.json.tmp package.json
  '';

  npmFlags = [ "--legacy-peer-deps" ];
  npmPackFlags = [ "--ignore-scripts" ];
  npmDepsFetcherVersion = 2;
  npmDepsHash = "sha256-5o1RZCsh4zv0VvDyHIHNftf8bKZ2Z2OqyLFUlVHl/Z4=";

  dontNpmBuild = true;

  passthru.updateScript = lib.getExe (writeShellApplication {
    name = "update-pi-web-access";
    runtimeInputs = [
      coreutils
      gnutar
      jq
      nix-update
      nodejs
    ];
    text = builtins.readFile ./update.sh;
  });
})
