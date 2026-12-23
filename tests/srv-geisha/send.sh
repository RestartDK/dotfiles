#!/usr/bin/env bash
# shellcheck disable=SC2034,SC2154
set -euo pipefail
shopt -s inherit_errexit
umask 077
source "$1/backup.sh"
source "$1/database.sh"
source "$1/native.sh"
# shellcheck source=modules/hosts/srv-geisha/_backup/check.sh
source "$2"
name=geisha
snapshot_host=srv-geisha
expected_receiver=$3
secrets=/run/geisha-onepassword
credentials
scratch=/var/tmp
work=$(mktemp -d "$scratch/backup.XXXXXXXX")
exports=$work/exports
inventory=$exports/inventory.json
required_groups=$work/groups.json
passwords=$secrets/backup-databases
state=/var/lib/geisha
publish=$state/stage
mkdir -p "$exports" "$publish" /fixture /sender-metrics
printf 'sample' >/fixture/id_ed25519
printf 'sample' >/fixture/id_ed25519.pub
mkdir '/fixture/empty dir'
ln -s id_ed25519 /fixture/link
touch /fixture/$'trailing\n '
printf '%s\n' '{"files":["uploads"],"postgres":["umami"],"redis":["cache"]}' >"$required_groups"
restore_account geisha-restore

seed_redis() {
  "${cli[@]}" SET demo recovered >/dev/null
  jq -n --arg pg "$1" --arg redis "$PWD/redis.sock" '
    {socket:$pg,user:"postgres",database:"postgres",table:"public.messages"} as $pgdb |
    {files:{rustdesk:["/fixture"],sparkyfitness:["/fixture"],umami:["/fixture"],uploads:["/fixture"]},
     postgres:{sparkyfitness:$pgdb,umami:$pgdb,dokploy:$pgdb},redis:{cache:{socket:$redis},dokploy:{socket:$redis}}} |
     .files.dokploy = ["/fixture"] | .files.binds = ["/fixture/id_ed25519"]' >"$inventory"
  jq '{postgres:(.postgres | map_values("")),redis:(.redis | map_values(""))}' "$inventory" >"$passwords"
  export_databases
}

seed_postgres() {
  "${sql[@]}" -c 'CREATE ROLE app; CREATE TABLE messages (body text); ALTER TABLE messages OWNER TO app;
    INSERT INTO messages VALUES (1); CREATE TABLE empty_table (body text);' >/dev/null
  sandbox redis_server '' seed_redis "$PWD"
}

sandbox postgres_server postgres seed_postgres
inventory_paths
check_inventory
# shellcheck source=tests/srv-geisha/migration/backup.sh
source "$5"

# Monthly retention keeps the last snapshot of the month and, when fewer
# than 12 months exist, also the oldest. The middle snapshot must disappear.
for day in 01 02 03; do
  repository backup --host srv-geisha --tag geisha-native --time "2020-01-$day 00:00:00" /fixture >/dev/null
done
upload_native /sender-metrics

# Reject corrupt exports, not just unreachable Redis servers.
printf 'REDIS0012corrupt' >"$work/broken.rdb"
set +e
(
  set -e
  sandbox redis_server "$work/broken.rdb" probe_redis
) >/dev/null 2>&1
status=$?
set -e
((status != 0))
