#!/usr/bin/env bash
set -euo pipefail
apply=$1
root=$(mktemp -d)
trap 'rm -rf "$root"' EXIT
export HOME="$root/home" XDG_CONFIG_HOME="$root/config" XDG_STATE_HOME="$root/state"
export NIXARCHY_FLAKE="$root/dotfiles"
base=hosts/$(uname -n)
menu=$XDG_CONFIG_HOME/nixarchy
mkdir -p "$menu" "$HOME" "$NIXARCHY_FLAKE/hosts/other"
cd "$NIXARCHY_FLAKE"
git init -q -b main
git config user.name Test
git config user.email test@example.com
printf '{ imports = [ ./%s/nixarchy-apps.nix ]; }\n' "$base" >flake.nix
git add flake.nix
git commit -qm initial
for part in apps services advanced home; do
  install -m600 "$NIXARCHY_TEMPLATES/$part-template.nix" "$menu/$part.nix"
done
run() { "$apply" --no-preview "$@" </dev/null; }
refuse() {
  local reason=$1
  shift
  if run "$@" >"$root/log" 2>&1; then exit 1; fi
  grep -Fq "$reason" "$root/log" || {
    cat "$root/log" >&2
    exit 1
  }
}

printf 'staged\n' >notes
git add notes
printf 'unstaged\n' >notes
touch hosts/other/nixarchy-apps.nix
sed -i '/#@ firefox /s/# //' "$menu/apps.nix"
sed -i '/#@ flatpak /s/# //' "$menu/services.nix"
sed -i '/#@pkgs-end/i\    hello  #@pkg hello' "$menu/home.nix"
refuse 'is not what you checked' --expect-sha256 apps=stale
printf '  example.password = "not-a-real-credential";\n' >>"$menu/advanced.nix"
refuse 'Not auto-staging custom content'
install -m600 "$NIXARCHY_TEMPLATES/advanced-template.nix" "$menu/advanced.nix"
sed -i 's/hello  #@pkg hello/hello  #@pkg other/' "$menu/home.nix"
refuse 'Not auto-staging custom content'
sed -i 's/hello  #@pkg other/hello  #@pkg hello/' "$menu/home.nix"
touch "$base/nixarchy/personal.nix"
refuse 'review untracked files'
rm "$base/nixarchy/personal.nix"
mkdir "$menu/packages"
touch "$menu/packages/draft.nix"
refuse 'review package drafts'
rm "$menu/packages/draft.nix"
[[ $(git diff --cached --name-only) == notes && ! -e $base/nixarchy/apps.nix ]]

# Updating from the partition must check both locks before changing either.
mkdir -p inputs/personal
touch inputs/personal/flake.nix
printf '<<<<<<< pending\n' >inputs/personal/flake.lock
if (cd inputs/personal && "$TRAITOR" update private) >"$root/log" 2>&1; then exit 1; fi
grep -Fq 'traitor: inputs/personal/flake.lock contains conflict markers' "$root/log"
rm inputs/personal/flake.lock

# Stop the real switch at traitor preflight, before nix flake archive.
printf '<<<<<<< pending\n' >flake.lock
refuse 'traitor: flake.lock contains conflict markers' --yes
[[ $(git show :notes) == staged && $(<notes) == unstaged ]]
[[ $(git diff --cached --name-only -- hosts) == "$(printf '%s\n' "$base/nixarchy-apps.nix" "$base/nixarchy/"{advanced,apps,home,services}.nix)" ]]
git show ":$base/nixarchy/apps.nix" | grep '^ *firefox.enable = true;'
git show ":$base/nixarchy/services.nix" | grep '^ *services.flatpak.enable = true;'
git show ":$base/nixarchy/home.nix" | grep '^ *hello  #@pkg hello'
"$apply" --home-plan --json | grep -q '"action":"copy"'
run --release-home
[[ ! -e $base/nixarchy/home.nix ]]
if grep -q './nixarchy/home.nix' "$base/nixarchy-apps.nix"; then exit 1; fi

# A fresh checkout restores picks; subsequent Git edits cannot erase pending ones.
applied=$XDG_STATE_HOME/nixarchy/applied
restore_menu() { "$TRAITOR" menu-seed "$PWD/$base/nixarchy" "$PWD/$base/nixarchy" "$menu" "$applied"; }
rm "$menu/apps.nix"
(
  flock -x 8
  restore_menu
  [[ ! -e $menu/apps.nix ]]
) 8>"$applied/lock"
restore_menu
cmp "$menu/apps.nix" "$base/nixarchy/apps.nix"
sed -i '/#@ firefox /s/firefox.enable/# firefox.enable/' "$menu/apps.nix"
restore_menu
grep -q '^ *# firefox.enable = true;' "$menu/apps.nix"
run
git show ":$base/nixarchy/apps.nix" | cmp - "$menu/apps.nix"
printf '# manual edit\n' >>"$base/nixarchy/apps.nix"
git add "$base/nixarchy/apps.nix"
index=$(git write-tree)
refuse 'changed in the checkout'
[[ $(git write-tree) == "$index" ]]
restore_menu
cmp "$menu/apps.nix" "$base/nixarchy/apps.nix"
