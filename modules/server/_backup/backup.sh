#!/usr/bin/env bash
# shellcheck disable=SC2034

private_file() {
  [[ -f $1 && ! -L $1 && $(stat -c %u:%a:%h -- "$1") =~ ^0:(400|600):1$ ]]
}

remote_repository() {
  local endpoint='^rest:https://(100\.(6[4-9]|[7-9][0-9]|1[01][0-9]|12[0-7])\.(0|[1-9][0-9]?|1[0-9]{2}|2[0-4][0-9]|25[0-5])\.(0|[1-9][0-9]?|1[0-9]{2}|2[0-4][0-9]|25[0-5])):8000/geisha/$'
  [[ $1 =~ $endpoint ]] || return 1
  local address=${BASH_REMATCH[1]}
  [[ $address == "${expected_receiver:-$address}" ]] || return 1
  ip -j route get "$address" | jq -e 'length == 1 and .[0].dev == "tailscale0"' >/dev/null
}

credential_line() {
  jq -eRs 'test("\\S") and test("^[^\\r\\n\\x00]+\\n?\\z")' "$1" >/dev/null
}

credentials() {
  local file
  for file in "$secrets"/restic-{repository,password,rest-password}; do
    private_file "$file"
    credential_line "$file"
  done
  private_file "$secrets/restic-ca"
  RESTIC_REPOSITORY=$(<"$secrets/restic-repository")
  remote_repository "$RESTIC_REPOSITORY"
  RESTIC_PASSWORD_FILE=$secrets/restic-password
  RESTIC_REST_PASSWORD=$(<"$secrets/restic-rest-password")
}

repository() (
  export RESTIC_REPOSITORY RESTIC_PASSWORD_FILE RESTIC_REST_PASSWORD
  export RESTIC_REST_USERNAME=geisha
  exec restic --no-cache --cacert "$secrets/restic-ca" "$@"
)

start_backup() {
  set -euo pipefail
  shopt -s inherit_errexit
  umask 077
  ulimit -c 0
  # Diagnostics from clients and database servers can contain credentials or row data.
  exec </dev/null 2>/dev/null
  [[ $EUID == 0 ]]
  name=$1
  restore_admin=${name}_restore
  snapshot_host=$2
  metric=
  state=/var/lib/$name
  secrets=/run/$name-onepassword
  passwords=$secrets/backup-databases
  [[ -d $state && ! -L $state && $(stat -c %u:%a "$state") == 0:700 ]]
  exec {lock}>>"$state/backup.lock"
  flock -n "$lock"
  rm -f -- "$state/restore-proof"
  publish=$(mktemp -d "$state/.backup.XXXXXXXX")
  trap 'status=$?; rm -rf -- "$publish" "${work:-}" "${metric:-}"; if ((status)); then echo "Backup or recovery verification failed"; fi' EXIT
  private_file "$state/backup.json"
  inventory=$publish/inventory.json
  jq -es 'select(length == 1) | .[0] | select(type == "object" and all(.. | strings; test("[\\r\\n\\x00]") | not))' \
    "$state/backup.json" >"$inventory"
  data_uuid=$(jq -er .data_uuid "$inventory")
  [[ $data_uuid =~ ^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$ ]]
  system_device=$(stat -c %d "$state")
}

prepare() {
  local mount=$1 scratch_device mounted
  [[ $mount == /* && $(realpath -e -- "$mount") == "$mount" ]]
  data_device=$(stat -c %d "$mount")
  mounted=$(findmnt -rn -M "$mount" -o FSTYPE,UUID)
  [[ $data_device != "$system_device" && $mounted == "ext4 $data_uuid" ]]
  scratch=/var/tmp
  if jq -e 'has("scratch")' "$inventory" >/dev/null; then
    scratch=$(jq -er .scratch "$inventory")
    [[ $scratch == "/mnt/$name-backup" && $(realpath -e "$scratch") == "$scratch" && $(stat -c %u:%a "$scratch") == 0:711 ]]
    scratch_device=$(stat -c %d "$scratch")
    [[ $scratch_device != "$data_device" && $scratch_device != "$system_device" ]]
    mountpoint -q "$scratch"
  fi
  credentials
  private_file "$passwords"
  jq -es 'length == 1 and (.[0] | type == "object")' "$passwords" >/dev/null
  work=$(mktemp -d "$scratch/backup.XXXXXXXX")
  exports=$work/exports
  mkdir "$exports"
  mv "$inventory" "$exports/inventory.json"
  inventory=$exports/inventory.json
  inventory_paths
  check_inventory
}

inventory_paths() {
  local path parent group populated root=${1:-}
  jq -e '.files | type == "object" and length > 0 and all(.[];
		type == "array" and length > 0 and all(.[]; type == "string" and startswith("/") and (test("[\\r\\n]") | not)))' \
    "$inventory" >/dev/null
  jq -c '.files[]' "$inventory" >"$work/groups"
  while read -r group; do
    populated=false
    jq -r '.[]' <<<"$group" >"$work/group"
    while IFS= read -r path; do
      [[ $path != / && $(realpath -e -- "$root$path") == "$root$path" && (-f $root$path || -d $root$path) ]]
      if [[ -z $root ]]; then
        [[ $state/ != "$path/"* && $secrets/ != "$path/"* && $path/ != "$secrets/"* && $work/ != "$path/"* ]]
      fi
      if ! $populated && [[ $(find "$root$path" -type f -size +0c -printf x -quit) == x ]]; then
        populated=true
      fi
    done <"$work/group"
    $populated
  done <"$work/groups"
  jq -r '.files[][]' "$inventory" | sort -u >"$work/paths"
  paths=()
  while IFS= read -r path; do
    for parent in "${paths[@]}"; do
      [[ $path != "$parent/"* ]] || continue 2
    done
    paths+=("$path")
  done <"$work/paths"
}

manifest() (
  local root=$1 output=$2
  shift 2
  (($# > 0)) || return 1
  cd "$root"
  # Compare the actual restored bytes, ownership, permissions and link targets, including empty entries.
  find "${@/#/.}" -printf "%y %m ${manifest_ids:-%U %G} %p\\0" | sort -T "$work" -z >"$output"
  if grep -zq '^[^fdl]' "$output"; then return 1; fi
  sed -zn 's/^f [0-7]* [0-9]* [0-9]* //p' "$output" | xargs -0r sha256sum --zero -- >"$output.files"
  sed -zn 's/^l [0-7]* [0-9]* [0-9]* //p' "$output" | xargs -0r readlink -z -- >"$output.links"
)

# Independent restores run without privileges: compare modes, content, empty
# directories and link targets. The root-only cutover drill also compares IDs.
portable_manifest() {
  local manifest_ids='0 0'
  manifest "$@"
}

upload() {
  local tag=$1
  shift
  snapshot_id=$(TZ=UTC repository backup --json --host "$snapshot_host" --tag "$tag" -- "$@" |
    tail -n 1 | jq -er 'select(.message_type == "summary") | .snapshot_id | select(test("^[0-9a-f]{64}\\z"))')
  [[ -n $snapshot_id ]]
}

snapshot() {
  local tag=$1 destination=$2 size free
  shift 2
  manifest / "$work/before" "$@"
  size=$(du -bscl -- "$@" | tail -n 1)
  free=$(df -B1 --output=avail "$work" | tail -n 1)
  ((free > ${size%%[[:space:]]*} + 256 * 1024 * 1024))
  upload "$tag" "$@"
  repository restore "$snapshot_id" --target "$destination" --verify >/dev/null
  manifest "$destination" "$work/after" "$@"
  cmp "$work/before" "$work/after" >/dev/null
  cmp "$work/before.files" "$work/after.files" >/dev/null
  cmp "$work/before.links" "$work/after.links" >/dev/null
}

verify_backup() {
  echo 'Backing up and verifying restored files'
  snapshot "$1" "$work/restore" "${paths[@]}" "$exports"
  echo 'Testing database recovery'
  recover "$work/restore$exports"
}

publish_success() {
  verified=$(date +%s)
  printf '%s\n' "$verified" >"$publish/backup-success"
  mv -fT "$publish/backup-success" "$state/backup-success"
}
