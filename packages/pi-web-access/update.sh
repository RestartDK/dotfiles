#!/usr/bin/env bash
set -euo pipefail

package=$UPDATE_NIX_ATTR_PATH
dir="packages/$package"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cp "$dir/package.nix" "$dir/package-lock.json" "$work/"
restore() {
  cp "$work/package.nix" "$work/package-lock.json" "$dir/"
  exit 1
}
trap restore ERR INT TERM

nix-update "$package" --flake --src-only --override-filename "$dir/package.nix"
version=$(nix eval --raw ".#$package.version")
archive=$(npm pack "$package@$version" --silent --pack-destination "$work")
tar -xzf "$work/$archive" -C "$work" package/package.json
jq 'del(.devDependencies)' "$work/package/package.json" >"$work/package.json"
mv "$work/package.json" "$work/package/package.json"
(
  cd "$work/package"
  npm install --package-lock-only --ignore-scripts --legacy-peer-deps --no-audit --no-fund
)
cp "$work/package/package-lock.json" "$dir/package-lock.json"
nix-update "$package" --flake --version=skip --no-src --build --override-filename "$dir/package.nix"
