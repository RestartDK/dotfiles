#!/usr/bin/env bash
set -euo pipefail

apply=$1
seed=$2
templates=$3
root=$(mktemp -d)
trap 'rm -rf "$root"' EXIT
export HOME="$root/home" XDG_CONFIG_HOME="$root/config" XDG_STATE_HOME="$root/state"
export NIXARCHY_FLAKE="$root/dotfiles"
host=$(uname -n)
base=hosts/$host
menu=$XDG_CONFIG_HOME/nixarchy
mkdir -p "$menu" "$HOME" "$NIXARCHY_FLAKE"
cd "$NIXARCHY_FLAKE"
git init -q -b main
git config user.name Test
git config user.email test@example.com
mkdir -p "$base/nixarchy" hosts/other
printf '{ imports = [ ]; }\n' >"$base/nixarchy-apps.nix"
cp "$base/nixarchy-apps.nix" hosts/other/nixarchy-apps.nix
printf '{ imports = [ ./%s/nixarchy-apps.nix ]; }\n' "$base" >flake.nix
git add hosts flake.nix
git commit -qm initial
for part in apps services advanced home; do
  install -m600 "$templates/$part-template.nix" "$menu/$part.nix"
done
bash "$seed" "$PWD/$base" "$templates" "$menu" "$XDG_STATE_HOME/nixarchy/traitor/$host"

# Preserve both sides of a partial stage, and never scoop up an adjacent file.
printf 'staged\n' >notes
git add notes
printf 'unstaged\n' >notes
printf 'private\n' >"$base/nixarchy/personal.nix"
sed -i '/#@ firefox /s/# //' "$menu/apps.nix"
sed -i '/#@ flatpak /s/# //' "$menu/services.nix"
sed -i '/#@pkgs-end/i\    hello  #@pkg hello' "$menu/home.nix"

run() { "$apply" --no-preview "$@" </dev/null; }
refuse() {
  local reason=$1
  shift
  if run "$@" >"$root/log" 2>&1; then
    echo 'Unexpectedly allowed apply' >&2
    exit 1
  fi
  grep -Fq "$reason" "$root/log" || {
    cat "$root/log" >&2
    exit 1
  }
}
refuse 'is not what you checked' --expect-sha256 apps=stale
printf '  example.password = "not-a-real-credential";\n' >>"$menu/advanced.nix"
refuse 'Not auto-staging custom content'
[[ $(git diff --cached --name-only) == notes && ! -e $base/nixarchy/apps.nix ]]
install -m600 "$templates/advanced-template.nix" "$menu/advanced.nix"

# A failed switch must leave a reviewable selection. The real traitor preflight
# stops on this conflict before it can archive inputs or invoke a system switch.
printf '<<<<<<< pending\n' >flake.lock
refuse 'traitor: flake.lock contains conflict markers' --yes
[[ $(git show :notes) == staged && $(<notes) == unstaged ]]
[[ $(git diff --cached --name-only -- hosts) == "$(printf '%s\n' "$base/nixarchy-apps.nix" "$base/nixarchy/"{advanced,apps,home,services}.nix)" ]]
git show ":$base/nixarchy/apps.nix" | grep -q '^ *firefox.enable = true;'
git show ":$base/nixarchy/services.nix" | grep -q '^ *services.flatpak.enable = true;'
git show ":$base/nixarchy/home.nix" | grep -q '^ *hello  #@pkg hello'
grep -q './nixarchy/home.nix' "$base/nixarchy-apps.nix"
"$apply" --home-plan --json | grep -q '"action":"copy"'

# Revising a queued pick is safe until somebody edits the generated copy.
sed -i '/#@ firefox /s/firefox.enable/# firefox.enable/' "$menu/apps.nix"
run
git show ":$base/nixarchy/apps.nix" | cmp - "$menu/apps.nix"
run --release-home
[[ ! -e $base/nixarchy/home.nix ]]
if grep -q './nixarchy/home.nix' "$base/nixarchy-apps.nix"; then exit 1; fi
printf '# manual edit\n' >>"$base/nixarchy/apps.nix"
git add "$base/nixarchy/apps.nix"
index=$(git write-tree)
refuse 'changed in the checkout'
[[ $(git write-tree) == "$index" ]]
git show ":$base/nixarchy/apps.nix" | cmp - "$base/nixarchy/apps.nix"
