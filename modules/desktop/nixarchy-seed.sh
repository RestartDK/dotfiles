#!/usr/bin/env bash
set -euo pipefail

host=$1
templates=$2
menu=$3
state=$4
[[ -z ${DRY_RUN:-} ]] || exit 0

umask 077
shopt -s nullglob
mkdir -p "$state" "$menu"

hash() {
  local sum
  if [[ -f $1 ]]; then
    sum=$(sha256sum <"$1")
    printf '%s\n' "${sum%% *}"
  else
    printf 'absent\n'
  fi
}

record() {
  local file=$1 value=$2 tmp
  if [[ -f $file && $(<"$file") == "$value" ]]; then return; fi
  mkdir -p "${file%/*}"
  tmp=$(mktemp "$file.XXXXXX")
  printf '%s\n' "$value" >"$tmp"
  mv -T "$tmp" "$file"
}

seed() {
  local name=$1 src="$host/nixarchy/$1" dst="$menu/$1" baseline="$state/$1"
  local template="$templates/${1%.nix}-template.nix" saved="$state/defaults/$1"
  local wanted previous='' current default oldDefault=absent tmp
  wanted=$(hash "$src")
  if [[ -f $baseline ]]; then
    previous=$(<"$baseline")
    # No Git change. A menu edit (including a deletion) is still pending.
    if [[ $previous == "$wanted" ]]; then return; fi
  fi

  if [[ -L $dst || (-e $dst && ! -f $dst) ]]; then
    printf 'traitor: not replacing non-regular file %s\n' "$dst" >&2
    return
  fi
  current=$(hash "$dst")
  default=$(hash "$template")
  if [[ -f $saved ]]; then oldDefault=$(<"$saved"); fi

  # Only an untracked selection can start from an upstream template. Once
  # managed, resetting it to that same template is itself a menu edit.
  if [[ $current == "$wanted" || ($wanted == absent && $current == "$default") ]]; then
    if [[ $current != absent && ! -w $dst ]]; then chmod u+w "$dst"; fi
  elif [[ -z $previous && $wanted == absent ]]; then
    # An existing local selection predating this activation has no Git copy.
    record "$baseline" absent
    return
  elif [[ $current == "$previous" || (${previous:-absent} == absent &&
    ($current == absent || $current == "$default" || $current == "$oldDefault")) ]]; then
    if [[ $wanted == absent && $default == absent ]]; then
      rm "$dst"
    else
      if [[ $wanted == absent ]]; then src=$template; fi
      mkdir -p "${dst%/*}"
      tmp=$(mktemp "$dst.XXXXXX")
      cp "$src" "$tmp"
      mv -T "$tmp" "$dst"
    fi
  else
    printf 'traitor: kept local changes to %s; reconcile with Git before applying\n' "$dst" >&2
    return
  fi

  # The upstream template can change between this activation and the first
  # Git selection. Keep its hash separate from apply's literal absent marker.
  if [[ $wanted == absent && $default != absent ]]; then record "$saved" "$default"; fi
  record "$baseline" "$wanted"
}

# The generated import belongs only in Git, not in the writable menu tree.
record "$state/nixarchy-apps.nix" "$(hash "$host/nixarchy-apps.nix")"
for part in apps services advanced flatsnap home; do
  seed "$part.nix"
done

# Include previous records to retire removed drafts, and local-only drafts
# to establish that they did not yet exist in Git.
if [[ -L $menu/packages ]]; then
  printf 'traitor: not replacing linked directory %s/packages\n' "$menu" >&2
  exit 0
fi
declare -A packages=()
for file in "$host/nixarchy/packages"/*.nix "$state/packages"/*.nix "$menu/packages"/*.nix; do
  packages["${file##*/}"]=1
done
for name in "${!packages[@]}"; do
  seed "packages/$name"
done
