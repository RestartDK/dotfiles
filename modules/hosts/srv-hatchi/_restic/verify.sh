#!/usr/bin/env bash
# shellcheck disable=SC2034,SC2154

# Read the repository locally, without Geisha's HTTP credential or write access.
read_repository() (
  export RESTIC_PASSWORD
  RESTIC_PASSWORD=$(<"$recovery_password")
  exec "${reader[@]}" restic --no-cache --no-lock -r "$repo" "$@"
)

select_snapshot() {
  local tag=$1 id=$2
  jq -er --arg tag "$tag" --arg id "$id" '
    map(select(.hostname == "srv-geisha" and .tags == [$tag] and
      (.id | test("^[0-9a-f]{64}\\z")) and ($id == "" or .id == $id)) |
      .epoch = (.time | sub("\\.[0-9]+Z$"; "Z") | fromdateiso8601)) |
    max_by(.epoch) | select(.epoch <= now) |
    [.id, .epoch, (.paths | map(select(test("/backup\\.[A-Za-z0-9]{8}/exports\\z"))) |
      select(length == 1) | .[0])] | select(length == 3) | @tsv'
}

verify_snapshot() {
  local tag=geisha-native id=${1:-} snapshot stamp export_path source path required_groups
  local destination=$work/restore
  if [[ -n $id ]]; then
    [[ $id =~ ^[0-9a-f]{64}$ ]]
    tag=geisha-migration
  fi
  read_repository snapshots --json --host srv-geisha --tag "$tag" | select_snapshot "$tag" "$id" >"$work/selected"
  IFS=$'\t' read -r snapshot stamp export_path <"$work/selected"
  [[ $export_path =~ ^(/[a-zA-Z0-9_-][a-zA-Z0-9._-]*)+/backup\.[a-zA-Z0-9]{8}/exports$ ]]
  mkdir "$destination"
  if [[ -n $owner ]]; then chown restic:restic "$destination"; fi
  read_repository restore "$snapshot" --verify --target "$destination" >/dev/null
  source=$destination$export_path
  [[ $(realpath -e -- "$source") == "$source" ]]
  # The sender controls restored files. Never follow exported symlinks or execute
  # its dumps as the repository owner, and never connect to the live databases.
  [[ -z $(find "$source" ! -type f ! -type d -print -quit) ]]
  inventory=$source/inventory.json
  if [[ -z $id ]]; then
    required_groups=$source/required-groups.json
  else
    jq -e '(.postgres | has("dokploy")) and (.redis | has("dokploy")) and (.files | has("dokploy") and has("binds"))' "$inventory" >/dev/null
  fi
  inventory_paths "$destination"
  check_inventory "$destination"
  if [[ -z $id ]]; then
    portable_manifest "$destination" "$work/actual" "${paths[@]}"
    for path in '' .files .links; do
      cmp "$source/expected$path" "$work/actual$path" >/dev/null
    done
  fi
  database_inventory
  recover "$source"
  if [[ -z $id ]]; then
    # Report the snapshot timestamp, NOT the drill time. Rechecking an old
    # snapshot must never hide an offline or failed sender.
    printf 'geisha_restored_snapshot_seconds %s\n' "$stamp" >"$metrics/.restore.tmp"
    chmod 0644 "$metrics/.restore.tmp"
    mv -fT "$metrics/.restore.tmp" "$metrics/restore.prom"
  fi
}

verify_geisha() {
  shopt -s inherit_errexit
  umask 077
  export TZ=UTC LC_ALL=C
  exec </dev/null 2>/dev/null
  repo=/srv/restic/geisha
  scratch=/srv/geisha-drills
  metrics=/var/lib/geisha-recovery-metrics
  recovery_password=$CREDENTIALS_DIRECTORY/password
  restore_admin=geisha_restore
  restore_account geisha-restore
  reader=(setpriv --reuid restic --regid restic --clear-groups --no-new-privs)
  exec {lock}<"$repo"
  flock -n "$lock"
  work=$(mktemp -d "$scratch/drill.XXXXXXXX")
  trap 'rm -rf -- "$work"' EXIT
  chmod 0711 "$work"
  verify_snapshot "$@"
}
