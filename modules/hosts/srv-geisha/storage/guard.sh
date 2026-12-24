#!/usr/bin/env bash
state=/var/lib/geisha
volume=/srv/geisha
stamp=$state/grub-package
[[ $EUID == 0 && $(uname -m) == x86_64 ]] || fail 'requires x86_64 root'
spec=$(inventory "$state")

case $1 in
grub)
  # Only the first installation in the target chroot permits a detached volume.
  action=grub-initial
  installed=''
  if [[ -e $stamp || -L $stamp ]]; then
    protected "$stamp"
    installed=$(<"$stamp")
    action=grub
  fi
  devices=$(probe "$spec" "$action")
  if [[ ${NIXOS_INSTALL_BOOTLOADER:-} == 1 || $installed != "$2" ]]; then
    disk=$(jq -er .disk.kname <<<"$devices")
    "$2/sbin/grub-install" --target=i386-pc --recheck --boot-directory=/boot "/dev/$disk"
    printf '%s' "$2" >"$stamp"
  fi
  ;;
prepare | verify)
  [[ $2 == ro || $2 == rw ]] || fail 'unknown mount mode'
  devices=$(probe "$spec" "$1")
  if [[ $1 == verify ]] || jq -e 'any(.data.mountpoints[]; . != null)' <<<"$devices" >/dev/null; then
    verify_mount "$volume" "$(jq -er '.data["maj:min"]' <<<"$devices")" "$2"
    exit 0
  fi
  [[ $2 == ro ]] || jq -e '.data.ro == false' <<<"$devices" >/dev/null || fail 'volume not writable'
  [[ $(realpath -m "$volume") == "$volume" ]] || fail 'volume mount path redirects'
  if [[ -e $volume ]]; then
    [[ -d $volume ]] || fail 'expected a volume directory'
    entry=$(find "$volume" -mindepth 1 -print -quit)
    [[ -z $entry ]] || fail 'volume would hide files'
  fi
  ln -sfnT "/dev/disk/by-uuid/$(jq -er .data_uuid <<<"$spec")" /run/geisha-data-device
  ;;
*) fail 'unknown storage operation' ;;
esac
