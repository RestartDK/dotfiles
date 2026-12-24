{ cfg, pkgs }:
let
  tokenFile = pkgs.lib.escapeShellArg cfg.tokenPath;
  credential = pkgs.writeShellScript "upgrade-github-credential" ''
    if [[ "$1" == get ]]; then
      printf 'username=x-access-token\npassword=%s\n' "$(<${tokenFile})"
    fi
  '';
in
''
  if [[ -s ${tokenFile} ]]; then
    export NIX_CONFIG="access-tokens = github.com=$(<${tokenFile})"
    export GIT_CONFIG_COUNT=1
    export GIT_CONFIG_KEY_0=credential.https://github.com.helper
    export GIT_CONFIG_VALUE_0=${credential}
  fi
''
