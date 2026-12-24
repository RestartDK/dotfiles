#!/usr/bin/env bash
set -euo pipefail

SEED=${SEED:-"$PWD/modules/desktop/nixarchy-seed.sh"}
root=$(mktemp -d "${TMPDIR:-/tmp}/nixarchy-seed.XXXXXX")
trap 'rm -rf "$root"' EXIT
host="$root/store/host"
src="$host/nixarchy"
templates="$root/templates"
menu="$root/home/.config/nixarchy"
state="$root/home/.local/state/nixarchy/traitor/host"

activate() {
  bash "$SEED" "$host" "$templates" "$menu" "$state"
}

assert_hash() {
  local sum
  sum=$(sha256sum <"$2")
  test "$(<"$state/$1")" = "${sum%% *}"
}

mkdir -p "$host" "$templates"
printf '{ imports = []; }\n' >"$host/nixarchy-apps.nix"
for part in apps services advanced home; do
  printf '{ ... }: { } # %s\n' "$part" >"$templates/$part-template.nix"
done

DRY_RUN=1 activate
test ! -e "$root/home"

# Upstream's fresh install has already populated the writable templates.
mkdir -p "$menu"
for part in apps services advanced home; do
  install -m600 "$templates/$part-template.nix" "$menu/$part.nix"
done
mkdir -p "$src/packages"
printf '{ imports = [ ./nixarchy/apps.nix ]; }\n' >"$host/nixarchy-apps.nix"
printf '{ programs.nixarchy.apps.brave.enable = true; }\n' >"$src/apps.nix"
printf '{ home.packages = []; }\n' >"$src/home.nix"
printf '{ services.flatpak.enable = true; }\n' >"$src/flatsnap.nix"
printf '{ pkgs }: pkgs.hello\n' >"$src/packages/hello.nix"
chmod 444 "$src/"*.nix "$src/packages/hello.nix"
activate
for name in apps.nix home.nix flatsnap.nix packages/hello.nix; do
  cmp "$menu/$name" "$src/$name"
  test ! -L "$menu/$name"
  test "$(stat -c %a "$menu/$name")" = 600
  assert_hash "$name" "$src/$name"
done
assert_hash nixarchy-apps.nix "$host/nixarchy-apps.nix"
test ! -e "$menu/nixarchy-apps.nix"
test "$(<"$state/services.nix")" = absent
cmp "$menu/services.nix" "$templates/services-template.nix"

# Menu edits and deletions survive both an unrelated rebuild and Git edits.
cp "$src/apps.nix" "$root/old-apps"
cp "$src/packages/hello.nix" "$root/old-hello"
cp "$templates/apps-template.nix" "$menu/apps.nix"
rm "$menu/packages/hello.nix"
activate
cmp "$menu/apps.nix" "$templates/apps-template.nix"
test ! -e "$menu/packages/hello.nix"
rm "$src/apps.nix" "$src/packages/hello.nix" "$src/home.nix"
printf '{ programs.nixarchy.apps.firefox.enable = true; }\n' >"$src/apps.nix"
printf '{ pkgs }: pkgs.cowsay\n' >"$src/packages/hello.nix"
printf '{ programs.git.enable = true; }\n' >"$src/home.nix"
printf '{ services.openssh.enable = true; }\n' >"$src/services.nix"
printf '{ ... }: { } # new upstream version\n' >"$templates/services-template.nix"
activate 2>"$root/warnings"
grep -Fq "$menu/apps.nix" "$root/warnings"
grep -Fq "$menu/packages/hello.nix" "$root/warnings"
cmp "$menu/apps.nix" "$templates/apps-template.nix"
test ! -e "$menu/packages/hello.nix"
assert_hash apps.nix "$root/old-apps"
assert_hash packages/hello.nix "$root/old-hello"
cmp "$menu/home.nix" "$src/home.nix"
cmp "$menu/services.nix" "$src/services.nix"

# Resolve by taking Git or reverting the local edit, then retire clean files.
cp "$src/apps.nix" "$menu/apps.nix"
cp "$root/old-hello" "$menu/packages/hello.nix"
activate
assert_hash apps.nix "$src/apps.nix"
cmp "$menu/packages/hello.nix" "$src/packages/hello.nix"
printf '{ pkgs }: pkgs.tree\n' >"$menu/packages/local.nix"
printf '{ programs.git.enable = false; }\n' >"$menu/home.nix"
rm -rf "$src"
printf '{ imports = []; }\n' >"$host/nixarchy-apps.nix"
DRY_RUN=1 activate
test -f "$menu/packages/hello.nix"
assert_hash apps.nix "$menu/apps.nix"
activate 2>"$root/warnings"
grep -Fq "$menu/home.nix" "$root/warnings"
test "$(<"$menu/home.nix")" = '{ programs.git.enable = false; }'
cmp "$menu/apps.nix" "$templates/apps-template.nix"
test ! -e "$menu/flatsnap.nix"
test ! -e "$menu/packages/hello.nix"
test -f "$menu/packages/local.nix"
for name in apps.nix flatsnap.nix packages/hello.nix packages/local.nix; do
  test "$(<"$state/$name")" = absent
done
assert_hash nixarchy-apps.nix "$host/nixarchy-apps.nix"

# A pre-existing selection of unknown origin cannot be claimed as synced.
menu="$root/other menu"
state="$root/other state"
mkdir -p "$src" "$menu"
printf '{ services.openssh.enable = true; }\n' >"$src/services.nix"
printf '{ services.openssh.enable = false; }\n' >"$menu/services.nix"
activate 2>"$root/warnings"
grep -Fq "$menu/services.nix" "$root/warnings"
test "$(<"$menu/services.nix")" = '{ services.openssh.enable = false; }'
test ! -e "$state/services.nix"
