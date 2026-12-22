#!/usr/bin/env bash
# shellcheck disable=SC2034

private_file() {
  [[ -f $1 && ! -L $1 && $(stat -c %u:%a:%h -- "$1") =~ ^0:(400|600):1$ ]]
}

public_address() {
  local address=$1
  case $address in
  *:*)
    [[ $address =~ ^[23][[:xdigit:]]{3}: &&
      ! $address =~ ^(2001:([01]?[[:xdigit:]]{0,2}|db8):|2002:|3fff:[[:xdigit:]]{0,3}:) ]]
    ;;
  *)
    [[ $address =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}$ ]]
    local a b c d
    IFS=. read -r a b c d <<<"$address"
    ((a > 0 && a < 224 && b < 256 && c < 256 && d < 256 && \
    a != 10 && a != 127 && ! (a == 100 && b >= 64 && b < 128) && ! (\
    a == 169 && b == 254) && ! (a == 172 && b >= 16 && b < 32) && ! (\
    a == 192 && (b == 168 || (b == 0 && (c == 0 || c == 2)) || (b == 88 && c == 99))) && ! (\
    a == 198 && (b == 18 || b == 19 || (b == 51 && c == 100))) && ! (\
    a == 203 && b == 0 && c == 113)))
    ;;
  esac
}

public_endpoints() {
  local address rest
  while read -r address rest; do
    public_address "$address"
  done <<<"$1"
}

remote_repository() {
  local endpoint='^s3:https://([A-Za-z0-9.-]+\.[A-Za-z0-9.-]+)(:([0-9]{1,5}))?/[A-Za-z0-9._/-]*[A-Za-z0-9._-][A-Za-z0-9._/-]*$'
  [[ $1 =~ $endpoint ]]
  local host=${BASH_REMATCH[1]} port=${BASH_REMATCH[3]:-443} addresses
  ((10#$port > 0 && 10#$port < 65536))
  addresses=$(getent -A ahosts -- "$host")
  public_endpoints "$addresses"
}

credential_line() {
  jq -eRs 'test("\\S") and test("^[^\\r\\n\\x00]+\\n?\\z")' "$1" >/dev/null
}

credentials() {
  local file
  for file in "$secrets"/restic-{repository,password,access-key,secret-key}; do
    private_file "$file"
    credential_line "$file"
  done
  remote_repository "$(<"$secrets/restic-repository")"
  RESTIC_REPOSITORY_FILE=$secrets/restic-repository
  RESTIC_PASSWORD_FILE=$secrets/restic-password
  AWS_ACCESS_KEY_ID=$(<"$secrets/restic-access-key")
  AWS_SECRET_ACCESS_KEY=$(<"$secrets/restic-secret-key")
}

repository() (
  export RESTIC_REPOSITORY_FILE RESTIC_PASSWORD_FILE AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY
  exec restic --no-cache "$@"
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
  local mount=$1 uid gid scratch_device mounted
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
  uid=$(id -u "$name-restore")
  gid=$(id -g "$name-restore")
  ((uid != 0 && gid != 0))
  restore_user=(setpriv --reuid "$uid" --regid "$gid" --clear-groups --no-new-privs)
  owner=$uid:$gid
  work=$(mktemp -d "$scratch/backup.XXXXXXXX")
  exports=$work/exports
  mkdir "$exports"
  mv "$inventory" "$exports/inventory.json"
  inventory=$exports/inventory.json
  inventory_paths
  check_inventory
}

inventory_paths() {
  local path parent group populated
  jq -e '.files | type == "object" and length > 0 and all(.[];
		type == "array" and length > 0 and all(.[]; type == "string" and startswith("/") and (test("[\\r\\n]") | not)))' \
    "$inventory" >/dev/null
  jq -c '.files[]' "$inventory" >"$work/groups"
  while read -r group; do
    populated=false
    jq -r '.[]' <<<"$group" >"$work/group"
    while IFS= read -r path; do
      [[ $path != / && $(realpath -e -- "$path") == "$path" && (-f $path || -d $path) &&
      $state/ != "$path/"* && $secrets/ != "$path/"* && $path/ != "$secrets/"* && $work/ != "$path/"* ]]
      if ! $populated && [[ $(find "$path" -type f -size +0c -printf x -quit) == x ]]; then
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
  cd "$root"
  # Compare the actual restored bytes, ownership, permissions and link targets, including empty entries.
  find "${@/#/.}" -printf '%y %m %U %G %p\0' | sort -T "$work" -z >"$output"
  if grep -zq '^[^fdl]' "$output"; then return 1; fi
  sed -zn 's/^f [0-7]* [0-9]* [0-9]* //p' "$output" | xargs -0r sha256sum --zero -- >"$output.files"
  sed -zn 's/^l [0-7]* [0-9]* [0-9]* //p' "$output" | xargs -0r readlink -z -- >"$output.links"
)

snapshot() {
  local tag=$1 destination=$2 size free
  shift 2
  manifest / "$work/before" "$@"
  size=$(du -bscl -- "$@" | tail -n 1)
  free=$(df -B1 --output=avail "$work" | tail -n 1)
  ((free > ${size%%[[:space:]]*} + 256 * 1024 * 1024))
  snapshot_id=$(repository backup --json --host "$snapshot_host" --tag "$tag" -- "$@" |
    tail -n 1 | jq -er 'select(.message_type == "summary") | .snapshot_id | select(test("^[0-9a-f]{64}\\z"))')
  [[ -n $snapshot_id ]]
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
