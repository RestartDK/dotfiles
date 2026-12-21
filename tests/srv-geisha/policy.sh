#!/usr/bin/env bash
set -euo pipefail

export FLAKE_DIR="$TMPDIR/fixture"
git init --quiet -b feature "$FLAKE_DIR"
touch "$FLAKE_DIR/flake.nix"

reject() {
  local expected=$1 status=0
  shift
  bash "$TRAITOR" "$@" >/dev/null 2>&1 || status=$?
  if [[ $status != "$expected" ]]; then
    echo "unexpected status $status: $*" >&2
    exit 1
  fi
}

for target in srv-geisha geisha; do
  reject 2 deploy "$target"
  HOSTNAME=$target reject 2 deploy srv-hatchi
  HOSTNAME=$target reject 2 deploy srv-nana
  reject 2 install srv-hatchi "root@$target" --confirm-destroy
  FLAKE_HOST=$target reject 2 re
  FLAKE_HOST=$target reject 2 test
done
for target in srv-nana srv-hatchi geisha '*' ''; do
  reject 2 deploy-geisha "$target" --confirm-deploy
done
reject 2 deploy-geisha srv-geisha
reject 2 deploy-geisha srv-geisha --confirm-deploy --hostname=srv-nana
reject 2 install srv-geisha
reject 2 install srv-geisha root@example.invalid --confirm-destroy
reject 2 install srv-geisha --confirm-install extra
reject 2 verify srv-geisha --skip-checks
# Even with the exact confirmation a feature branch cannot install or deploy.
reject 1 deploy-geisha srv-geisha --confirm-deploy
reject 1 install srv-geisha --confirm-install
reject 1 install srv-geisha --preflight
reject 1 install srv-geisha --preflight-detached
reject 2 install srv-geisha --preflight-detached --confirm-install

caddy validate --config "$CADDYFILE" --adapter caddyfile
# Exercise the loopback route alone. Never launch public vhosts or contact ACME.
caddy adapt --config "$CADDYFILE" --adapter caddyfile | jq -e '
  .apps.http.servers |= with_entries(select(.value.listen == ["127.0.0.1:9080"])) |
  select(.apps.http.servers | length == 1) |
  {admin:{disabled:true},apps:{http:.apps.http}}
' >"$TMPDIR/local.json"
caddy run --config "$TMPDIR/local.json" &
server=$!
trap 'kill "$server"' EXIT
curl --retry 5 --retry-connrefused --retry-delay 1 --max-time 3 -fs http://localhost:9080/healthz
[[ $(curl -s -o /dev/null -w '%{http_code}' http://localhost:9080/) == 404 ]]
touch "${out:?}"
