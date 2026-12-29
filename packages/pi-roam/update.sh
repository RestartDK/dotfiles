#!/usr/bin/env bash
set -euo pipefail

pin=packages/pi-roam/release.json
current=$(jq -er .url "$pin")
base=https://dl.earendil.com/pi-roam-mac/stable
feed=$(curl -fsSL "$base/appcast.xml")
field() {
  xmllint --nonet --xpath "string(/rss/channel/item[1]/$1)" - <<<"$feed"
}

version=$(field '*[local-name()="shortVersionString"]')
build=$(field '*[local-name()="version"]')
url=$(field 'enclosure/@url')
if [[ ! $version =~ ^[0-9]+\.[0-9]+\.[0-9]+$ || ! $build =~ ^[0-9]+$ || $url != "$base/files/Pi-Roam-$build.dmg" ]]; then
  echo "Unexpected Pi Roam release in $base/appcast.xml" >&2
  exit 1
fi

# Sparkle can publish another build of the same version.
if [[ $current == "$url" ]]; then
  echo "Pi Roam $version ($build) is already pinned"
  exit 0
fi

hash=$(nix store prefetch-file --json "$url" | jq -er .hash)
tmp=$(mktemp "$pin.XXXXXX")
trap 'rm -f "$tmp"' EXIT
jq -n --arg version "$version" --arg url "$url" --arg hash "$hash" '{version: $version, url: $url, hash: $hash}' >"$tmp"
mv "$tmp" "$pin"
echo "Pinned Pi Roam $version ($build)"
