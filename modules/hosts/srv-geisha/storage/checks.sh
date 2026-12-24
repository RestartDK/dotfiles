#!/usr/bin/env bash
set -euo pipefail
shopt -s inherit_errexit
umask 077
: "${storage:?missing storage checks}"

fail() {
  printf 'Geisha storage: %s\n' "$1" >&2
  exit 1
}

protected() {
  local path=$1
  [[ $(realpath -e "$path") == "$path" ]] || fail 'redirected bootstrap or inventory path'
  if [[ ${2:-} == directory ]]; then
    [[ -d $path && $(stat -c '%u:%g:%a' "$path") == 0:0:700 ]] || fail 'unsafe directory'
  else
    [[ -f $path && $(stat -c '%u:%g:%a:%h' "$path") == 0:0:600:1 ]] || fail 'unsafe file'
  fi
}

inventory() {
  protected "$1" directory
  protected "$1/storage.json"
  jq -ces 'select(length == 1) | .[0]' "$1/storage.json"
}

check_inventory() {
  jq -e -L "$storage" --arg product "$1" --argjson bios "$2" \
    'include "checks"; inventory($product; $bios)' >/dev/null
}

device_id() {
  [[ -b $1 ]] || fail 'expected a block device'
  stat -Lc '%Hr:%Lr' "$1"
}

partition_table() {
  partx --show --noheadings --output START,TYPE,SCHEME,NR "$1"
}

check_disks() {
  jq -ce -L "$storage" --argjson spec "$1" --arg disk "$2" --arg root "$3" --arg data "$4" \
    --argjson rescue "$5" --argjson prepared "$6" --argjson detached "$7" --arg table "$8" \
    'include "checks"; disks($spec; $disk; $root; $data; $rescue; $prepared; $detached; $table)'
}

probe() {
  local spec=$1 action=$2 rescue=false prepared=true detached=false
  local bios=true disk volume rows disk_id root_id data_id='' table='' path
  case $action in
  preflight) rescue=true prepared=false ;;
  preflight-detached) rescue=true prepared=false detached=true ;;
  install) rescue=true detached=true ;;
  grub-initial) detached=true ;;
  prepare | verify | grub) ;;
  *) fail 'unknown probe mode' ;;
  esac
  [[ ! -e /sys/firmware/efi ]] || bios=false
  check_inventory "$(</sys/class/dmi/id/product_uuid)" "$bios" <<<"$spec"
  disk=$(jq -er .system_disk <<<"$spec")
  volume=/dev/disk/by-uuid/$(jq -er .data_uuid <<<"$spec")
  if [[ $action == prepare ]]; then
    udevadm wait --timeout=30 "$volume"
  fi
  rows=$(lsblk --list --bytes --json --properties-by blkid --output \
    KNAME,PKNAME,MAJ:MIN,TYPE,SIZE,START,RO,FSTYPE,LABEL,UUID,PTTYPE,MOUNTPOINTS)
  disk_id=$(device_id "$disk")
  root_id=$(device_id "$(jq -er .root_partition <<<"$spec")")
  if ! "$detached"; then
    data_id=$(device_id "$volume")
  fi
  if "$prepared"; then
    jq -e --arg id "$disk_id" 'any(.blockdevices[]; .["maj:min"] == $id and .type == "disk")' <<<"$rows" >/dev/null ||
      fail 'system disk not a whole device'
    table=$(partition_table "$disk")
    [[ $(device_id /dev/disk/by-label/GEISHA_ROOT) == "$root_id" ]] || fail 'root label mismatch'
  fi
  if ! "$rescue"; then
    for path in / /boot; do
      [[ $(stat -Lc '%Hd:%Ld' "$path") == "$root_id" ]] || fail 'wrong running root or boot'
    done
  fi
  check_disks "$spec" "$disk_id" "$root_id" "$data_id" "$rescue" "$prepared" "$detached" "$table" <<<"$rows"
}

check_mount() {
  jq -Rse -L "$storage" --arg path "$1" --arg id "$2" --arg mode "$3" \
    'include "checks"; mounted($path; $id; $mode)' >/dev/null
}

verify_mount() {
  [[ $(realpath -e "$1") == "$1" ]] || fail 'mount path redirects'
  check_mount "$@" </proc/self/mountinfo
}
