#!/usr/bin/env bash
set -euo pipefail
storage=$1
# shellcheck source=modules/hosts/srv-geisha/_storage/checks.sh
source "$storage/checks.sh"
# shellcheck source=modules/hosts/srv-geisha/_migration/install.sh
source "$2"

reject() {
  if ("$@") &>/dev/null; then
    fail "unexpected success: $1 at line ${BASH_LINENO[0]}"
  fi
}

tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
spec='{
  "product_uuid":"00000000-0000-0000-0000-000000000001",
  "root_uuid":"00000000-0000-0000-0000-000000000002",
  "data_uuid":"00000000-0000-0000-0000-000000000003",
  "system_disk":"/dev/disk/by-id/synthetic",
  "root_partition":"/dev/disk/by-id/synthetic-part1"
}'
product=$(jq -r .product_uuid <<<"$spec")
check_inventory "$product" true <<<"$spec"
reject check_inventory "$product" false <<<"$spec"
for change in '.system_disk="/dev/sda"' '.root_partition="/dev/sda1"' '.data_uuid=.root_uuid' \
  '.product_uuid=.root_uuid' '.data_uuid="00000000-0000-0000-0000-000000000000"' \
  '.system_disk+="\n"' '.root_partition+="\n"'; do
  reject check_inventory "$product" true <<<"$(jq "$change" <<<"$spec")"
done

rows=$(jq -cn --argjson spec "$spec" '
  def device($name; $id; $size): {
    kname:$name, pkname:null, "maj:min":$id, type:"disk", size:($size*1073741824), ro:false,
    mountpoints:[null], fstype:null, label:null, uuid:null, pttype:null
  };
  {blockdevices:[
    device("system";"8:0";38) + {pttype:"dos"},
    device("system1";"8:1";37) + {type:"part",pkname:"system",start:2048,uuid:$spec.root_uuid,label:"GEISHA_ROOT",fstype:"ext4"},
    device("volume";"8:16";60) + {uuid:$spec.data_uuid,fstype:"ext4"}
  ]}')

alter() {
  jq -c --argjson spec "$spec" ".blockdevices |= ($1)" <<<"${2:-$rows}"
}

mbr='2048 0x83 dos 1'
attached() {
  check_disks "$spec" 8:0 8:1 8:16 true true false "${1-$mbr}"
}

original=$(alter '.[1] += {fstype:"btrfs",label:"fedora"} | . + [.[1] + {kname:"system2","maj:min":"8:2",size:1073741824,uuid:null}]')
reject attached <<<"$original"
check_disks "$spec" 8:0 8:1 8:16 true false false '' <<<"$original" |
  jq -e '.disk.kname == "system" and .root.fstype == "btrfs" and .data.kname == "volume"' >/dev/null
reject check_disks "$spec" 8:0 8:1 8:16 true false false '' <<<"$(alter '.[3].mountpoints=["/boot"]' "$original")"

for prepared in false true; do
  pair=$(alter '.[0:2]' "$rows")
  if ! "$prepared"; then pair=$(alter '.[0:2]' "$original"); fi
  reject check_disks "$spec" 8:0 8:1 '' true "$prepared" false "$mbr" <<<"$pair"
  reject check_disks "$spec" 8:0 8:1 '' false "$prepared" false "$mbr" <<<"$pair"
  detached=(check_disks "$spec" 8:0 8:1 '' true "$prepared" true "$mbr")
  for extra in '[]' '[{kname:"iso","maj:min":"11:0",type:"rom"}]'; do
    "${detached[@]}" <<<"$(alter ". + $extra" "$pair")" |
      jq -e '.disk.kname == "system" and .root.kname == "system1" and .data == null' >/dev/null
  done
  for extra in "{type:\"disk\",uuid:\$spec.data_uuid}" '{type:"disk"}' "{type:\"loop\",uuid:\$spec.data_uuid}" \
    '{type:"part",pkname:"system",mountpoints:["/boot"]}'; do
    reject "${detached[@]}" <<<"$(alter ". + [{kname:\"extra\",\"maj:min\":\"8:2\"} + $extra]" "$pair")"
  done
done

image=$tmp/synthetic.img
truncate -s 16M "$image"
printf '\x00\x00\x00\x00\x83\x00\x00\x00\x00\x08\x00\x00\x00\x20\x00\x00' | dd of="$image" bs=1 seek=446 conv=notrunc status=none
printf '\x55\xaa' | dd of="$image" bs=1 seek=510 conv=notrunc status=none
actual=$(partition_table "$image")
attached "$actual" <<<"$(alter '[.[2],.[0],.[1]]')" | jq -e '.disk.pttype == "dos" and .root.start == 2048 and .data.kname == "volume"' >/dev/null
attached <<<"$rows" >/dev/null
running=$(alter '.[1].mountpoints=["/"] | .[2].mountpoints=["/srv/geisha"]')
check_disks "$spec" 8:0 8:1 8:16 false true false "$mbr" <<<"$running" >/dev/null
reject check_disks "$spec" 8:0 8:1 8:16 false true false "$mbr" <<<"$(alter 'del(.[2].mountpoints)' "$running")"
for table in '' '2048 synthetic gpt 1' '63 0x83 dos 1' "$mbr"$'\n4096 0x83 dos 2'; do
  reject attached "$table" <<<"$rows"
done
reject attached '63 0x83 dos 1' <<<"$(alter '.[1].start=63')"
bios_type=21686148-6449-6e6f-744e-656564454649
efi_type=c12a7328-f81f-11d2-ba4b-00a0c93ec93b
gpt="2048 synthetic gpt 1
4096 $bios_type gpt 2"
bios=$(alter '. + [.[1] + {kname:"system2","maj:min":"8:2",size:1048576,start:4096,uuid:null,label:null,fstype:null}]')
attached "$gpt" <<<"$bios" | jq -e '.disk.pttype == "gpt" and .root.kname == "system1"' >/dev/null
reject attached "$gpt" <<<"$(alter '.[3].fstype="ext4"' "$bios")"
reject attached "$gpt" <<<"$(alter '.[3].size=512' "$bios")"
reject attached "${gpt/gpt/dos}" <<<"$bios"
reject attached "${gpt/2168/1168}" <<<"$bios"

fedora_table="135168 synthetic gpt 1
2048 $efi_type gpt 14
133120 $bios_type gpt 15"
fedora=$(alter '.[0].pttype="gpt" | .[1].start=135168 |
  .[3] += {kname:"system15","maj:min":"8:15",start:133120} |
  . + [.[3] + {kname:"system14","maj:min":"8:14",start:2048,size:67108864,fstype:"vfat"}]' "$bios")
for prepared in false true; do
  snapshot=$fedora
  table=$fedora_table
  if ! "$prepared"; then
    snapshot=$(alter '.[1] += {fstype:"btrfs",label:"fedora"}' "$fedora")
    table=''
  fi
  check_disks "$spec" 8:0 8:1 8:16 true "$prepared" false "$table" <<<"$snapshot" |
    jq -e '.root.kname == "system1" and .data.kname == "volume"' >/dev/null
  detached=(check_disks "$spec" 8:0 8:1 '' true "$prepared" true "$table")
  "${detached[@]}" <<<"$(alter 'del(.[2])' "$snapshot")" |
    jq -e '.root.kname == "system1" and .data == null' >/dev/null
  reject "${detached[@]}" <<<"$snapshot"
done

recovery=$(alter '.[1].mountpoints=["/"] | .[2].mountpoints=["/srv/geisha"]' "$fedora")
recover=(check_disks "$spec" 8:0 8:1 8:16 false true false "$fedora_table")
"${recover[@]}" <<<"$recovery" >/dev/null
reject "${recover[@]}" <<<"$(alter '.[4].mountpoints=["/boot/efi"]' "$recovery")"
check_disks "$spec" 8:0 8:1 '' false true true "$fedora_table" <<<"$(alter 'del(.[2])' "$recovery")" >/dev/null
reject check_disks "$spec" 8:0 8:1 '' false true true "$fedora_table" <<<"$recovery"

for change in '.[4].fstype="ext4"' '.[4].size+=1' '.[4].mountpoints=["/boot/efi"]' \
  '.[3].fstype="vfat"' '.[3].size=512'; do
  reject attached "$fedora_table" <<<"$(alter "$change" "$fedora")"
done
for table in "${fedora_table/$efi_type/other}" "${fedora_table/$bios_type/other}" \
  "${fedora_table/gpt 14/gpt 13}" "${fedora_table/gpt 15/gpt 16}"; do
  reject attached "$table" <<<"$fedora"
done
reject attached "${fedora_table%$'\n'*}" <<<"$(alter 'del(.[3])' "$fedora")"
for kind in "$efi_type" "$bios_type" other; do
  source_index=4
  if [[ $kind == "$bios_type" ]]; then source_index=3; fi
  extra=$(alter ". + [.[${source_index}] + {kname:\"system16\",\"maj:min\":\"8:32\",start:78000000}]" "$fedora")
  reject attached "$fedora_table"$'\n'"78000000 $kind gpt 16" <<<"$extra"
done

for change in '.[0].size=64424509440' '.[0].mountpoints=["/"]' '.[1].pkname="volume"' \
  '.[1].uuid=.[2].uuid' '.[1].mountpoints=["[SWAP]"]' '.[1].label="other"' \
  '.[2].mountpoints=["/srv/geisha"]' '.[2].fstype="xfs"' ".[2].uuid=\$spec.product_uuid" \
  '.[2].size=40802189312' '.[2] += {type:"part",pkname:"system"}' '.[2].pttype="dos"' \
  '.[1].ro=true' '.[0].ro=true' '.[1].size=1048576' '.[0].fstype="ext4"'; do
  reject attached <<<"$(alter "$change")"
done
reject check_disks "$spec" 8:0 8:1 8:0 true true false "$mbr" <<<"$rows"
for extra in '{uuid:.[2].uuid}' '{uuid:.[1].uuid}' '{label:"GEISHA_ROOT"}' '{pkname:"volume"}' '{pkname:"system1"}'; do
  reject attached <<<"$(alter ". + [{kname:\"other\",\"maj:min\":\"8:32\",type:\"disk\"} + $extra]")"
done

line='45 12 8:16 / /srv/geisha ro,nosuid,nodev - ext4 /dev/volume ro,norecovery'
check_mount /srv/geisha 8:16 ro <<<"$line"
check_mount /srv/geisha 8:16 ro <<<"${line/norecovery/noload}"
writable=${line//ro,/rw,}
check_mount /srv/geisha 8:16 rw <<<"${writable/,norecovery/}"
for mounts in '' "$line"$'\n'"$line" "${line/8:16/8:1}" "${line/ \/ / \/sub }" "${line/,norecovery/}" \
  "${line//ro,/rw,}" "${line/,nodev/}" "${line/,nosuid/}" "${line/ext4/xfs}" "${line/ro,norecovery/rw,norecovery}"; do
  reject check_mount /srv/geisha 8:16 ro <<<"$mounts"
done

printf -v hash '%064d' 0
proof="v1 $(jq -r .data_uuid <<<"$spec") $product $hash 1000"
check_proof "$spec" 4600 <<<"$proof"
reject check_proof "$spec" 4601 <<<"$proof"
reject check_proof "$spec" 999 <<<"$proof"
reject check_proof "$spec" 1000 <<<"$proof"$'\n'"$proof"
reject check_proof "$spec" 1100 <<<"${proof/$hash/${hash:1}}"
reject check_proof "$spec" 1100 <<<"$proof"$'\n'
reject check_proof "$spec" 1100 < <(printf '%s' "$proof")
for field in product_uuid data_uuid; do
  reject check_proof "$(jq ".$field=.root_uuid" <<<"$spec")" 1100 <<<"$proof"
done

root=$tmp/root
base=$tmp/bootstrap
mkdir -p "$root/lost+found" "$base"/{etc/ssh,var/lib/{geisha,opnix,tailscale}}
check_empty "$root"
touch "$root/lost+found/recovered"
reject check_empty "$root"
rm "$root/lost+found/recovered"
rmdir "$root/lost+found"
ln -s "$base" "$root/lost+found"
reject check_empty "$root"
unlink "$root/lost+found"
ssh-keygen -q -t ed25519 -N '' -f "$base/$host_key"
pin=$(<"$base/$host_key.pub")
echo 'synthetic' >"$base/$token"
echo '{"synthetic":true}' >"$base/$refs"
jq '{data_uuid}' <<<"$spec" >"$base/$backup"
echo "$spec" >"$base/var/lib/geisha/storage.json"
echo '{"_machinekey":"dGVzdA==","_current-profile":"cHJvZmlsZS10ZXN0","profile-test":"dGVzdA=="}' >"$base/$identity"
check_seeds "$base" "$spec" "$pin"
touch "$base/var/lib/geisha/deploy-enabled"
seed "$root" "$base"
[[ ! -e $root/var/lib/geisha/deploy-enabled ]]
for name in "${seeds[@]}"; do
  [[ $(stat -c '%a' "$root/$name") == 600 ]]
  cmp "$root/$name" "$base/$name"
done
check_seeds "$root" "$spec" "$pin"
reject check_empty "$root"
reject check_seeds "$base" "$spec" 'ssh-ed25519 mismatch'
reject check_seeds "$base" "$(jq '.data_uuid=.root_uuid' <<<"$spec")" "$pin"
for state in '{"_machinekey":"dGVzdA=="}' '{"_machinekey":"!","profile-test":"dGVzdA=="}' \
  '{"_machinekey":"dGVzdA==","profile-test":"bad!"}'; do
  echo "$state" >"$base/$identity"
  reject check_seeds "$base" "$spec" "$pin"
done
cp "$root/$identity" "$base/$identity"
echo '{}' >"$base/$refs"
reject check_seeds "$base" "$spec" "$pin"
cp "$root/$refs" "$base/$refs"
for value in '' 'two words' $'two\nlines'; do
  echo "$value" >"$base/$token"
  reject check_seeds "$base" "$spec" "$pin"
done
