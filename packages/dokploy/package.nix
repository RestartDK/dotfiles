{
  buildNpmPackage,
  fetchurl,
  jq,
  lib,
  nodejs,
}:

buildNpmPackage (finalAttrs: {
  pname = "dokploy";
  version = "0.30.7";

  src = fetchurl {
    url = "https://registry.npmjs.org/@dokploy/cli/-/cli-${finalAttrs.version}.tgz";
    hash = "sha256-VzIGi0Auxghd2giYVYIS6MdmkMxlLI1ZokT2ScMAdxM=";
  };

  patches = [ ./config-path.patch ];

  postPatch = ''
    cp ${./package-lock.json} package-lock.json
    ${lib.getExe jq} 'del(.devDependencies)' package.json > package.json.tmp
    mv package.json.tmp package.json
  '';

  npmFlags = [ "--ignore-scripts" ];
  npmPackFlags = [ "--ignore-scripts" ];
  npmDepsFetcherVersion = 2;
  npmDepsHash = "sha256-BJe3sF2Aa5rjkinn/o81eDFwoCtim9M4yaconVAc98Y=";
  dontNpmBuild = true;

  doInstallCheck = true;
  nativeInstallCheckInputs = [ nodejs ];
  installCheckPhase = ''
    runHook preInstallCheck
    export HOME="$TMPDIR/home"
    export XDG_CONFIG_HOME="$HOME/.config"
    export DOKPLOY_CLIENT="$out/lib/node_modules/@dokploy/cli/dist/client.js"
    "$out/bin/dokploy" --help > /dev/null
    node --input-type=module <<'NODE'
    import assert from 'node:assert/strict';
    import { statSync } from 'node:fs';
    const { readAuthConfig, saveAuthConfig } = await import(process.env.DOKPLOY_CLIENT);
    saveAuthConfig('https://example.invalid', 'test-token');
    assert.deepEqual(readAuthConfig(), { url: 'https://example.invalid', token: 'test-token' });
    assert.equal(statSync(process.env.XDG_CONFIG_HOME + '/dokploy/config.json').mode & 0o777, 0o600);
    process.env.DOKPLOY_URL = 'https://override.invalid';
    process.env.DOKPLOY_API_KEY = 'environment-token';
    assert.deepEqual(readAuthConfig(), { url: 'https://override.invalid', token: 'environment-token' });
    NODE
    runHook postInstallCheck
  '';

  meta = {
    description = "Command-line client for Dokploy";
    homepage = "https://github.com/Dokploy/cli";
    license = lib.licenses.mit;
    mainProgram = "dokploy";
    platforms = lib.platforms.unix;
  };
})
