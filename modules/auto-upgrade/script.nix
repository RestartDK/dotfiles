{
  cfg,
  pkgs,
  rebuild,
}:

# The run both platforms share. NIX_CONFIG carries the token for this run only,
# so it never lands in nix.conf or in the process list.
pkgs.writeShellScript "auto-upgrade" ''
  set -euo pipefail
  if [ -r ${cfg.tokenPath} ]; then
    NIX_CONFIG="access-tokens = github.com=$(${pkgs.coreutils}/bin/cat ${cfg.tokenPath})"
    export NIX_CONFIG
  fi
  exec ${rebuild} switch --flake ${pkgs.lib.escapeShellArg "${cfg.flake}#${cfg.host}"} --refresh
''
