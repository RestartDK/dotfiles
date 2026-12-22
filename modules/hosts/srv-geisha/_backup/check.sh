#!/usr/bin/env bash
# shellcheck disable=SC2154

check_inventory() {
  jq -e '(.files | has("rustdesk") and has("sparkyfitness") and has("uploads") and has("umami")) and
		(.postgres | has("sparkyfitness") and has("umami"))' "$inventory" >/dev/null
  local path
  while IFS= read -r path; do
    if [[ -f $path/id_ed25519 && -s $path/id_ed25519 && ! -L $path/id_ed25519 &&
      -f $path/id_ed25519.pub && -s $path/id_ed25519.pub && ! -L $path/id_ed25519.pub ]]; then
      return 0
    fi
  done < <(jq -r '.files.rustdesk[]' "$inventory")
  return 1
}
