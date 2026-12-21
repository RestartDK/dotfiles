#!/usr/bin/env bash
set -euo pipefail

# Run as root before the first copy and again inside deploy-rs activation.
# Neither the installer nor a NixOS generation creates this marker.
marker=/var/lib/geisha/deploy-enabled
[[ $(</etc/hostname) == srv-geisha && -x /run/current-system/bin/switch-to-configuration ]]
[[ -f $marker && ! -L $marker && $(stat -c %u:%g:%a "$marker") == 0:0:600 ]]
[[ $(<"$marker") == srv-geisha ]]
mountpoint -q /srv/geisha
systemctl is-active --quiet geisha-data.service
