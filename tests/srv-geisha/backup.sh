#!/usr/bin/env bash
# shellcheck disable=SC2034,SC2154
set -euo pipefail
shopt -s inherit_errexit
umask 077
export LC_ALL=C HOME=/nonexistent
source "$1/backup.sh"
source "$1/database.sh"
# shellcheck source=modules/hosts/srv-geisha/_backup/check.sh
source "$2"
# shellcheck source=modules/hosts/srv-geisha/_migration/backup.sh
source "$3"

reject() {
  local status
  set +e
  (
    set -e
    "$@"
  ) >/dev/null 2>&1
  status=$?
  set -e
  if ((status == 0)); then
    printf 'unexpected success: %s\n' "$1" >&2
    exit 1
  fi
}

for endpoint in /volume/backups local:/tmp s3:https://example.org/bucket rest:http://100.64.1.1:8000/geisha/ \
  rest:https://localhost:8000/geisha/ rest:https://100.63.1.1:8000/geisha/ rest:https://100.128.1.1:8000/geisha/ \
  rest:https://100.64.1.1:8000/other/ rest:https://100.64.1.1:8000/geisha/../ rest:https://100.64.1.1:8000/geisha/; do
  reject remote_repository "$endpoint"
done
reject docker_selector '{"socket":"/tmp"}'
reject docker_selector '{"container":"app","service":"app"}'
reject docker_selector '{"container":"app","socket":"/tmp"}'
[[ $(docker_selector '{"container":"app.db"}') == 'name=^/app\.db$' ]]
[[ $(docker_selector '{"service":"app"}') == 'label=com.docker.swarm.service.name=app' ]]

root=$(mktemp -d)
trap 'rm -rf -- "$root"' EXIT
scratch=$root
state=$root/state
metrics=$root/metrics
secrets=$root/secrets
mkdir "$state"
work=$(mktemp -d "$state/backup.XXXXXXXX")
exports=$work/exports
inventory=$exports/inventory.json
passwords=$secrets/backup-databases
publish=$state/publish
name=geisha
snapshot_host=srv-geisha
restore_admin=geisha_restore
restore_user=()
owner=
data_uuid=7b100334-7e06-415b-85b5-31a06161453f
product_uuid=39a134cc-382c-4bd6-aa5f-e36c35b08129
mkdir -p "$exports" "$secrets" "$metrics" "$publish"
system_device=$(stat -c %d "$state")
# Local, isolated repository for exercising real dumps and restore probes.
repo=$root/repo
recovery_password=$secrets/recovery
reader=()
repository() {
  restic --no-cache -r "$repo" --password-file "$secrets/password" "$@"
}
printf 'isolated-roundtrip\n' >"$secrets/password"
printf 'independent-drill\n' >"$recovery_password"
credential_line "$secrets/password"
for bad in '' '   ' 'first\nsecond' 'first\n\n' 'first\0second'; do
  printf '%b' "$bad" >"$secrets/invalid"
  reject credential_line "$secrets/invalid"
done
repository init >/dev/null
repository key add --new-password-file "$recovery_password" >/dev/null
# shellcheck source=modules/hosts/srv-hatchi/_restic/verify.sh
source "$RECOVERY"

for label in rustdesk sparkyfitness umami uploads dokploy binds; do
  mkdir "$root/$label"
  printf '%s\0\xff' "$label" >"$root/$label/state file"
done
mkdir "$root/uploads/empty dir"
touch "$root/uploads/empty" "$root/uploads/"$'trailing\n '
ln -s 'state file' "$root/uploads/link"
ln -s "$root/uploads" "$root/alias"
identity=$root/rustdesk/id_ed25519
printf 'synthetic identity' >"$identity"
jq -n --arg root "$root" --arg data_uuid "$data_uuid" '
  {data_uuid:$data_uuid,
   files:{rustdesk:[$root+"/rustdesk"],sparkyfitness:[$root+"/sparkyfitness"],umami:[$root+"/umami"],
     uploads:[$root+"/uploads",$root+"/uploads/empty"],dokploy:[$root+"/dokploy"],binds:[$root+"/binds/state file"]},
   postgres:{sparkyfitness:{},umami:{},dokploy:{}},redis:{dokploy:{},cache:{}}}' >"$inventory"

invalid_inventory() {
  jq --arg root "$root" "$1" "$inventory" >"$work/invalid"
  inventory=$work/invalid
  inventory_paths
  check_inventory
  check_migration
}

reject check_inventory
printf 'synthetic public identity' >"$identity.pub"
inventory_paths
check_inventory
check_migration
[[ ${#paths[@]} == 6 ]]
reject invalid_inventory '.files.binds |= map(sub("/state file$";""))'
reject invalid_inventory '.files.uploads=[]'
for bad in 'uploads/empty dir' alias state secrets/password; do
  reject invalid_inventory ".files.uploads=[\$root+\"/$bad\"]"
done
reject invalid_inventory 'del(.redis.dokploy)'
reject invalid_inventory 'del(.postgres.dokploy)'
reject invalid_inventory 'del(.postgres.sparkyfitness)'
reject invalid_inventory 'del(.files.dokploy)'

printf '%s\n' '{"postgres":[],"redis":[],"files":[]}' >"$work/no-groups.json"
required_groups=$work/no-groups.json check_inventory
required_groups=$4
reject check_inventory
jq --arg root "$root" '
  .postgres.extra = {user:"postgres",database:"postgres",table:"public.messages"} |
  .redis.extra = {port:6379} |
  .files.extra = [$root+"/uploads"] |
  .redis.cache = {port:6380} |
  .postgres.umami = .postgres.extra
' "$inventory" >"$work/native.json"
inventory=$work/native.json check_inventory
invalid_native_inventory() {
  local inventory=$work/invalid
  jq "$1" "$work/native.json" >"$inventory"
  check_inventory
}
for kind in postgres redis files; do
  reject invalid_native_inventory "del(.$kind.extra)"
  reject invalid_native_inventory ".$kind.extra = null"
done
reject invalid_native_inventory '.postgres.extra = {}'
reject invalid_native_inventory '.redis.extra = {}'
reject invalid_native_inventory '.files.extra = []'
reject invalid_native_inventory 'del(.redis.cache)'
unset required_groups

check_system_binds <<<"$root/binds/state file
$identity"
printf 'also required' >"$root/other.conf"
reject check_system_binds <<<"$root/other.conf"
mkfifo "$root/fifo"
reject manifest / "$work/bad" "$root/fifo"

source "$1/native.sh"
reject connection '{"container":"app"}'
reject connection '{"socket":"relative"}'

seed_redis() {
  local pg=$1
  "${cli[@]}" SET example survived >/dev/null
  printf '%s' "synthetic: \$pass" | "${cli[@]}" -x CONFIG SET requirepass >/dev/null
  jq --arg pg "$pg" --arg redis "$PWD/redis.sock" '
    .postgres[] = {socket:$pg,user:"postgres",database:"postgres",table:"public.messages"} |
    .redis[] = {socket:$redis}' "$inventory" >"$work/connected"
  mv "$work/connected" "$inventory"
  jq '{postgres:(.postgres | map_values("")),redis:(.redis | map_values("synthetic: $pass"))}' "$inventory" >"$passwords"
  export_databases
}

seed_postgres() {
  "${sql[@]}" -c "CREATE ROLE app; CREATE TABLE messages (body text); ALTER TABLE messages OWNER TO app;
    INSERT INTO messages VALUES ('survived'); CREATE TABLE empty_table (body text);" >/dev/null
  sandbox redis_server '' seed_redis "$PWD"
}

sandbox postgres_server postgres seed_postgres
start=$(date +%s)
verify_migration
proof=$state/restore-proof
read -r version volume host id stamp <"$proof"
[[ $version == v1 && $volume == "$data_uuid" && $host == "$product_uuid" && $stamp -ge $start ]]
[[ $(stat -c %a "$proof") == 600 && $(stat -c %Y "$state/backup-success") -ge $start ]]
[[ ! -e $metrics/backup.prom ]]
repository snapshots --json | jq -e --arg id "$id" '
  any(.[]; .id == $id and .tags == ["geisha-migration"] and .hostname == "srv-geisha") and
  any(.[]; .tags == ["geisha-evidence"])' >/dev/null
cmp "$work/evidence$publish/restore-proof" "$proof"
cmp "$identity" "$work/restore$identity"
[[ $(readlink "$work/restore$root/uploads/link") == 'state file' && -d "$work/restore$root/uploads/empty dir" ]]

check_value() {
  [[ $("${cli[@]}" GET example) == survived ]]
}
for label in dokploy cache; do
  cp "$exports/$label.rdb" "$work/$label.rdb"
  sandbox redis_server "$work/$label.rdb" check_value
done

drill() {
  local work inventory
  local -a paths
  work=$(mktemp -d "$root/drill.XXXXXXXX")
  verify_snapshot "$@"
}
drill "$id"
reject drill "${id//?/0}"
[[ ! -e $metrics/restore.prom ]]
rm "$proof"
rm -rf -- "$work/restore"
required_groups=$work/no-groups.json
upload_native "$metrics"
metric=$metrics/backup.prom
[[ $(stat -c %a "$metric") == 644 && $(<"$metric") == "server_backup_uploaded_seconds $(<"$state/backup-success")" ]]
drill
restored=$(<"$metrics/restore.prom")
[[ $restored =~ ^geisha_restored_snapshot_seconds\ [0-9]+$ ]]
reject drill "$snapshot_id"
repository snapshots --json | jq -e 'any(.[]; .tags == ["geisha-native"])' >/dev/null
[[ ! -e $proof ]]

printf 'last good\n' >"$state/backup-success"
printf 'last metric\n' >"$metric"
for probe_table in missing empty_table; do
  rm -rf -- "$work/restore"
  jq -c --arg table "public.$probe_table" 'if .key == "sparkyfitness" then .value.table=$table else . end' "$work/postgres" >"$work/broken"
  mv "$work/broken" "$work/postgres"
  if [[ $probe_table == missing ]]; then
    reject verify_migration
  else
    jq '.postgres.sparkyfitness.table="public.empty_table"' "$inventory" >"$work/invalid-probe"
    mv "$work/invalid-probe" "$inventory"
    upload geisha-native "${paths[@]}" "$exports"
    reject drill
    [[ $(<"$metrics/restore.prom") == "$restored" ]]
  fi
  [[ ! -e $proof && $(<"$state/backup-success") == 'last good' && $(<"$metric") == 'last metric' ]]
done
printf 'REDIS0012corrupt' >"$work/broken.rdb"
reject sandbox redis_server "$work/broken.rdb" probe_redis
