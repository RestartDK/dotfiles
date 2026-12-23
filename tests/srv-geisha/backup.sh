#!/usr/bin/env bash
# shellcheck disable=SC2034,SC2154
# Fast input checks. The receiver VM owns the database and Restic round trip.
set -euo pipefail
source "$1/backup.sh"
# shellcheck source=modules/hosts/srv-geisha/_backup/check.sh
source "$2"
# shellcheck source=modules/hosts/srv-geisha/_migration/backup.sh
source "$3"

reject() {
  # Guard functions rely on errexit, which an `if` around the call disables.
  local status
  set +e
  (
    set -e
    "$@"
  ) >/dev/null 2>&1
  status=$?
  set -e
  if ((status == 0)); then
    echo "unexpected success: $*" >&2
    exit 1
  fi
}

for endpoint in /volume/backups rest:http://100.64.1.1:8000/geisha/ rest:https://localhost:8000/geisha/ \
  rest:https://100.64.1.1:8000/other/ rest:https://100.64.1.1:8000/geisha/../; do
  reject remote_repository "$endpoint"
done
reject docker_selector '{"socket":"/tmp"}'
reject docker_selector '{"container":"app","service":"app"}'
[[ $(docker_selector '{"container":"app.db"}') == 'name=^/app\.db$' ]]
[[ $(docker_selector '{"service":"app"}') == 'label=com.docker.swarm.service.name=app' ]]

root=$(mktemp -d)
trap 'rm -rf -- "$root"' EXIT
state=$root/state
work=$state/stage
secrets=$root/secrets
inventory=$work/inventory.json
mkdir -p "$work" "$secrets" "$root/data" "$root/empty"
system_device=$(stat -c %d "$state")
for bad in '' 'first\nsecond' 'first\0second'; do
  printf '%b' "$bad" >"$secrets/invalid"
  reject credential_line "$secrets/invalid"
done

identity=$root/data/id_ed25519
printf 'fixture' >"$identity"
ln -s "$root/data" "$root/alias"
mkfifo "$root/fifo"
reject manifest / "$work/bad" "$root/fifo"

validate() {
  jq -n --arg root "$root" '
    [$root+"/data"] as $dir | {files:{rustdesk:$dir,sparkyfitness:$dir,umami:$dir,uploads:$dir,
      dokploy:$dir,binds:[$root+"/data/id_ed25519"],extra:$dir},
      postgres:{sparkyfitness:{},umami:{database:"umami"},dokploy:{},extra:{database:"extra"}},
      redis:{dokploy:{},cache:{port:6380},extra:{port:6379}}} | '"$1" >"$inventory"
  inventory_paths
  check_inventory
  check_migration
}

reject validate . # missing public half of the RustDesk identity
printf 'fixture' >"$identity.pub"
validate 'del(.files.extra,.postgres.extra,.redis.extra)'
check_system_binds <<<"$identity"
touch "$root/uncovered.conf"
reject check_system_binds <<<"$root/uncovered.conf"
for change in 'del(.redis.dokploy)' 'del(.postgres.dokploy)' 'del(.postgres.sparkyfitness)' \
  'del(.files.dokploy)' '.files.binds=.files.rustdesk'; do
  reject validate "$change"
done
for bad in empty alias state secrets/invalid; do
  reject validate ".files.uploads=[\$root+\"/$bad\"]"
done

required_groups=$4
validate .
for kind in postgres redis files; do
  reject validate "del(.$kind.extra)"
  reject validate ".$kind.extra = null"
done
reject validate '.postgres.extra = {}'
reject validate '.redis.extra = {}'
reject validate '.files.extra = []'
reject validate 'del(.redis.cache)'
source "$1/native.sh"
reject connection '{"container":"app"}'
reject connection '{"socket":"relative"}'
