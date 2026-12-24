#!/usr/bin/env bash
set -euo pipefail

script=$1/modules/desktop/retire-desktop-shortcuts.sh
root=$(mktemp -d)
trap 'rm -rf "$root"' EXIT
apps="$root/user data/applications"
state="$root/user state"
migrate() { bash "$script" "$root/user data" "$state"; }

migrate
[[ ! -e $state ]]
mkdir -p "$apps"
cat >"$root/config" <<'EOF'
[Desktop Entry]
Name=NixOS Config
GenericName=NixOS Configuration
Comment=Open the NixOS configuration repository
Exec=xdg-open /home/dkumlin/Projects/nix-config
Icon=folder
Terminal=false
Type=Application
Categories=Settings;System;
Keywords=settings;nixos;nix;config;
EOF
cat >"$root/power" <<'EOF'
[Desktop Entry]
Name=Power
GenericName=Power Menu
Comment=Log out, reboot, or shut down
Exec=wlogout
Icon=system-shutdown
Terminal=false
Type=Application
Categories=Settings;System;
Keywords=settings;power;logout;reboot;shutdown;
EOF

config=$apps/settings-nixos-config.desktop
power=$apps/settings-power.desktop
cp "$root/config" "$config"
echo '# customized' >>"$config"
ln -s "$root/power" "$power"
cp "$root/power" "$apps/settings-custom.desktop"
migrate
[[ ! -e $state && -L $power ]]
grep -qx '# customized' "$config"
cmp "$root/power" "$apps/settings-custom.desktop"

rm "$power"
cp "$root/power" "$power"
cp "$root/config" "$config"
migrate
[[ ! -e $power && ! -e $config ]]
migrate
backups=("$state"/desktop-shortcuts.*)
[[ ${#backups[@]} == 1 ]]
cmp "$root/config" "${backups[0]}/settings-nixos-config.desktop"
cmp "$root/power" "${backups[0]}/settings-power.desktop"
