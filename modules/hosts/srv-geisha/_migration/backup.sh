#!/bin/bash -p
# shellcheck disable=SC2034,SC2154
set -euo pipefail

check_migration() {
  local file
  jq -e '(.postgres | has("dokploy")) and (.redis | has("dokploy")) and (.files | has("dokploy") and has("binds"))' \
    "$inventory" >/dev/null
  while IFS= read -r file; do
    if [[ -f $file && $(stat -c %d "$file") == "$system_device" ]]; then return 0; fi
  done < <(jq -r '.files.binds[]' "$inventory")
  return 1
}

docker_selector() {
  jq -er 'select((has("service") != has("container")) and (has("socket") | not)) |
    if has("service") then "label=com.docker.swarm.service.name=" + (.service | select(type == "string" and length > 0))
    else "name=^/" + (.container | select(test("^[A-Za-z0-9][A-Za-z0-9_.-]*\\z")) | gsub("\\."; "\\.")) + "$" end' <<<"$1"
}

connection() {
  local selector id pid
  selector=$(docker_selector "$1")
  id=$(docker ps --no-trunc --filter "$selector" -q)
  [[ $id =~ ^[0-9a-f]{64}$ ]]
  pid=$(docker inspect -f '{{.State.Pid}}' "$id")
  [[ $pid =~ ^[1-9][0-9]*$ ]]
  # Enter only the database network namespace. Never run dump tools inside a container.
  prefix=(nsenter --target "$pid" --net --)
  host=127.0.0.1
}

check_system_binds() {
  local source path device
  while IFS= read -r source; do
    source=$(realpath -e -- "$source")
    device=$(stat -c %d "$source")
    if [[ -S $source || $device != "$system_device" ]]; then continue; fi
    for path in "${paths[@]}"; do
      [[ $source/ != "$path/"* ]] || continue 2
    done
    return 1
  done
}

docker_binds() {
  local -a containers
  docker ps -aq --no-trunc >"$work/containers"
  mapfile -t containers <"$work/containers"
  ((${#containers[@]}))
  docker inspect --type container --format '{{json .Mounts}}' "${containers[@]}" |
    jq -sr --argjson count "${#containers[@]}" '
			if length != $count then error("missing container") else .[] | (. // [])[] | select(.Type == "bind") |
			if (.Source | startswith("/") and (test("[\\r\\n\\x00]") | not)) then .Source else error("invalid bind") end end' |
    check_system_binds
}

verify_migration() {
  verify_backup geisha-migration
  printf 'v1 %s %s %s %s\n' "$data_uuid" "$product_uuid" "$snapshot_id" "$(date +%s)" >"$publish/restore-proof"
  chmod 0600 "$publish/restore-proof"
  snapshot geisha-evidence "$work/evidence" "$publish/restore-proof"
  publish_success
  mv -fT "$publish/restore-proof" "$state/restore-proof"
}

migration_backup() {
  local docker_root mount
  start_backup geisha srv-geisha
  mount=$(jq -er .data_mount "$inventory")
  prepare "$mount"
  restore_account geisha-restore
  check_migration
  product_uuid=$(</sys/class/dmi/id/product_uuid)
  product_uuid=${product_uuid,,}
  [[ $product_uuid =~ ^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$ ]]
  docker_root=$(docker info -f '{{.DockerRootDir}}')
  [[ $(stat -Lc %d -- "$docker_root") == "$data_device" ]]
  export_databases
  docker_binds
  verify_migration
}

if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
  [[ $EUID == 0 && $# == 0 ]]
  exec env -i PATH="$PATH" LC_ALL=C HOME=/nonexistent /bin/bash -p -seuo pipefail -- "$0" <<'BASH'
dir=$(dirname -- "$(realpath -e -- "$1")")
source "$dir/../../../server/_backup/backup.sh"
source "$dir/../../../server/_backup/database.sh"
source "$dir/../_backup/check.sh"
source "$1"
migration_backup
BASH
fi
