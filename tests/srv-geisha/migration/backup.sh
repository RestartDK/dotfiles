#!/usr/bin/env bash
# shellcheck disable=SC2034,SC2154
# Exercise the Fedora proof with the receiver VM's real repository and dumps.
# shellcheck source=modules/hosts/srv-geisha/_migration/backup.sh
source "$4"
restore_admin=geisha_restore
data_uuid=$(cat /proc/sys/kernel/random/uuid)
product_uuid=$(cat /proc/sys/kernel/random/uuid)
system_device=$(stat -c %d "$state")
check_migration
proof=$state/restore-proof

# An uploaded snapshot with an unusable database must not unlock installation.
jq -c '.value.table="public.empty_table"' "$work/postgres" >"$work/empty"
mv "$work/empty" "$work/postgres"
set +e
(
  set -e
  verify_migration
) >/dev/null 2>&1
status=$?
set -e
[[ $status != 0 && ! -e $proof && ! -e $state/backup-success ]]
rm -rf -- "$work/restore"
database_inventory
start=$(date +%s)
verify_migration
read -r version volume host id stamp <"$proof"
[[ $version == v1 && $volume == "$data_uuid" && $host == "$product_uuid" && $stamp -ge $start ]]
[[ $id =~ ^[0-9a-f]{64}$ && $(stat -c %a "$proof") == 600 ]]
cmp "$work/evidence$publish/restore-proof" "$proof"
cmp /fixture/id_ed25519 "$work/restore/fixture/id_ed25519"
[[ $(readlink "$work/restore/fixture/link") == id_ed25519 && -d "$work/restore/fixture/empty dir" ]]
printf '%s\n' "$id" >/run/verified-migration-id
