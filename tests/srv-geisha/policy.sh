#!/usr/bin/env bash
set -euo pipefail

export FLAKE_DIR="$TMPDIR/fixture"
git init --quiet -b feature "$FLAKE_DIR"
touch "$FLAKE_DIR/flake.nix"
mkdir -p "$FLAKE_DIR/modules/hosts/srv-geisha"
cp "$VPS_MODULE" "$FLAKE_DIR/modules/hosts/srv-geisha/vps.nix"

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
  reject 1 deploy "$target"
  reject 2 deploy "$target" --remote-build
  reject 2 deploy "$target" --skip-checks
  reject 2 deploy "$target" --dry-run --automatic
  reject 2 deploy "$target" --dry-run --dry-run
  reject 2 deploy "$target" --hostname=srv-nana
  reject 2 deploy "$target" --automatic
  reject 2 verify "$target" policy extra
  HOSTNAME=$target reject 2 deploy nana
  HOSTNAME=$target reject 2 deploy srv-hatchi
  HOSTNAME=$target reject 2 deploy srv-nana
  reject 2 install srv-hatchi "root@$target" --confirm-destroy
  FLAKE_HOST=$target reject 2 re
  FLAKE_HOST=$target reject 2 test
done
reject 2 install srv-hatchi root@GEISHA --confirm-destroy
reject 2 install srv-hatchi root@srv-geisha.example.invalid --confirm-destroy
for target in srv-unknown srv-geisha.example.invalid GEISHA srv-srv-geisha '*' ''; do
  reject 2 deploy "$target" --dry-run
done
reject 2 deploy srv-nana --automatic
reject 2 deploy geisha --confirm-deploy
reject 2 deploy-vps srv-geisha --confirm-deploy
reject 2 plan homelab
reject 2 install srv-geisha
reject 2 install srv-geisha root@example.invalid --confirm-destroy
reject 2 install srv-geisha --confirm-install extra
reject 2 verify srv-geisha --skip-checks
reject 1 install srv-geisha --confirm-install
reject 1 install srv-geisha --preflight
reject 1 install srv-geisha --preflight-detached
reject 2 install srv-geisha --preflight-detached --confirm-install

cat >rules-test.yml <<EOF
rule_files: $RULE_FILES
evaluation_interval: 1h
tests:
  - interval: 1h
    input_series:
      - series: server_backup_verified_seconds
        values: '1+0x32'
    alert_rule_test:
      - {eval_time: 30h, alertname: ServerRestoreOverdue, exp_alerts: []}
      - {eval_time: 32h, alertname: ServerRestoreOverdue, exp_alerts: [{}]}
  - interval: 1h
    alert_rule_test:
      - {eval_time: 1h, alertname: ServerRestoreOverdue, exp_alerts: [{}]}
EOF
promtool test rules rules-test.yml

caddy validate --config "$CADDYFILE" --adapter caddyfile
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

blackbox_exporter --config.file="$PROBE_CONFIG" --web.listen-address=127.0.0.1:9115 &
exporter=$!
trap 'kill "$server" "$exporter"' EXIT
probe() {
  curl --retry 5 --retry-connrefused --retry-delay 1 --max-time 8 -fs \
    "http://127.0.0.1:9115/probe?module=http&target=http://localhost:9080/$1" |
    grep "^probe_success $2$"
}
probe healthz 1
probe missing 0
touch "${out:?}"
