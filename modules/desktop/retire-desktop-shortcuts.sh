#!/usr/bin/env bash
set -euo pipefail

applications=$1/applications
state=$2
[[ -d $applications && ! -L $applications ]] || exit 0

# Match the entire original entry, not just its Exec line or filename.
backup=''
while read -r hash name; do
  file=$applications/$name
  [[ -f $file && ! -L $file ]] || continue
  actual=$(sha256sum <"$file")
  [[ ${actual%% *} == "$hash" ]] || continue

  if [[ -z $backup ]]; then
    mkdir -p "$state"
    backup=$(mktemp -d "$state/desktop-shortcuts.XXXXXXXX")
    printf 'Backing up legacy desktop shortcuts to %s\n' "$backup"
  fi
  mv -- "$file" "$backup/"
done <<'SHORTCUTS'
6baa87e9ba594826e1ba0aa93efc6479e2a843933a46737215f5619a7867977e  hyprland-settings.desktop
a34fd7ba0638efbdc6119efbb22dc6b4bd093490e8051c44af49c7cd0650c2d5  settings-appearance.desktop
c326c501e567c11a03c3821ce78a57383d105324cc20e313420148c12c277495  settings-bluetooth.desktop
72f92921745a4fc55c2e8ac72404111bddbfae6f135e0c809bb9df1c330477c2  settings-displays.desktop
02eca6ab96892af76529b504481f484b2eee44a4d9f8839f341707c738f0af73  settings-network.desktop
b6741c7ba7a683f14fa9ec780e017e7e692121851eb691c13162cff0c8ad2d9b  settings-nixos-config.desktop
1a1c896c5e5c7d0731b67765027d0b960ddad94a6c5d34849a6665ce676b8b03  settings-nvidia.desktop
b493226c11ca413c80376e19fa5b34931664cf580e7a0889ba08e5d3868c9169  settings-power.desktop
97065fcc15ff856ec98f96cb2104105dd57d98fb6f91a9a32859e385fdf88a56  settings-printers.desktop
0f4382ae9d352aea8ec80f97ed8becd422095ad8e7b537a3711dd55fb9708f47  settings-sound.desktop
ea35011d392fc9b012a9748c0e892c27a74a052e522b5d4c6cef0a9f9ac3055d  settings-system-info.desktop
SHORTCUTS
