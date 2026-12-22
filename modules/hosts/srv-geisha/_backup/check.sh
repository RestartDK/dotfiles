#!/usr/bin/env bash
# shellcheck disable=SC2154

check_inventory() {
  # The standalone migration script has no native service registrations.
  if [[ -v required_groups ]]; then
    jq -e --slurpfile required "$required_groups" '
      . as $inventory |
      all($required[0] | to_entries[];
        .key as $kind |
        all(.value[]; $inventory[$kind][.] |
          type == (if $kind == "files" then "array" else "object" end) and length > 0))
    ' "$inventory" >/dev/null
  fi
  jq -e '(.files | has("rustdesk") and has("sparkyfitness") and has("uploads") and has("umami")) and
		(.postgres | has("sparkyfitness") and has("umami"))' "$inventory" >/dev/null
  local path
  while IFS= read -r path; do
    path=${1:-}$path
    if [[ -f $path/id_ed25519 && -s $path/id_ed25519 && ! -L $path/id_ed25519 &&
      -f $path/id_ed25519.pub && -s $path/id_ed25519.pub && ! -L $path/id_ed25519.pub ]]; then
      return 0
    fi
  done < <(jq -r '.files.rustdesk[]' "$inventory")
  return 1
}
