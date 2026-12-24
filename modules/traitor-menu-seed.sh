#!/usr/bin/env bash
set -euo pipefail
source_dir=$1 checkout=$2 menu=$3 applied=$4
mkdir -p "$menu" "$applied"
# Apply holds this through activation. It has already updated its records;
# waiting for it here would deadlock the switch.
exec 9>"$applied/lock"
flock -n 9 || exit 0
for part in apps services advanced home flatsnap; do
  src=$source_dir/$part.nix dst=$menu/$part.nix
  [[ -f $src && ! -L $dst ]] || continue
  key=$(printf %s "$checkout/$part.nix" | sha256sum | cut -c1-16)
  record=$applied/$key
  if ! cmp -s "$src" "$dst"; then
    if [[ -e $dst ]]; then
      if [[ -f $record ]]; then
        sha256sum <"$dst" | cmp -s - "$record" || continue
      else
        cmp -s "$dst" "${NIXARCHY_TEMPLATES:-/etc/nixarchy}/$part-template.nix" || continue
      fi
    fi
    install -m600 "$src" "$dst"
  fi
  sha256sum <"$src" >"$record"
done
