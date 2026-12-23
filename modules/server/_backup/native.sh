#!/usr/bin/env bash
# shellcheck disable=SC2034,SC2154

connection() {
  jq -e '(has("container") or has("service")) | not' <<<"$1" >/dev/null
  prefix=()
  host=$(jq -er 'if has("socket") then .socket | select(startswith("/")) else "127.0.0.1" end' <<<"$1")
}

upload_native() {
  local metrics=$1
  cp "$required_groups" "$exports/required-groups.json"
  portable_manifest / "$exports/expected" "${paths[@]}"
  upload "$name-native" "${paths[@]}" "$exports"
  metric=$(mktemp "$metrics/.backup.XXXXXXXX")
  publish_success
  printf 'server_backup_uploaded_seconds %s\n' "$verified" >"$metric"
  chmod 0644 "$metric"
  mv -fT "$metric" "$metrics/backup.prom"
}

native_backup() {
  [[ $# == 4 && $4 == --native ]]
  start_backup "$1" "$2"
  prepare "$3"
  export_databases
  upload_native /var/lib/server-metrics
}
