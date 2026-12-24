#!/usr/bin/env bash
# shellcheck disable=SC2154
# shellcheck source=modules/hosts/srv-geisha/migration/install.sh
source "$2"

printf -v hash '%064d' 0
proof="v1 $(jq -r .data_uuid <<<"$spec") $product $hash 1000"
check_proof "$spec" 4600 <<<"$proof"
reject check_proof "$spec" 4601 <<<"$proof"
reject check_proof "$spec" 999 <<<"$proof"
reject check_proof "$spec" 1000 <<<"$proof"$'\n'"$proof"
reject check_proof "$spec" 1100 <<<"${proof/$hash/${hash:1}}"
reject check_proof "$spec" 1100 < <(printf '%s' "$proof")
for field in product_uuid data_uuid; do
  reject check_proof "$(jq ".$field=.root_uuid" <<<"$spec")" 1100 <<<"$proof"
done

root=$tmp/root
base=$tmp/bootstrap
cd "$tmp"
mkdir -p "$root/lost+found" "$base"/{etc/ssh,var/lib/{geisha,sops-nix,tailscale}}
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
encrypted=modules/hosts/srv-geisha/backup.yaml
mkdir -p "$(dirname "$encrypted")"
age-keygen -o "$base/$age_key" 2>/dev/null
recipient=$(age-keygen -y "$base/$age_key")
printf 'keys:\n  - &geisha %s\n' "$recipient" >.sops.yaml
encrypt_backup() {
  sops encrypt --config /dev/null --age "$1" --input-type json --output-type yaml /dev/stdin >"$encrypted"
}
fixture='{"restic-repository":"repo","restic-ca":"cert","restic-password":"pw","restic-rest-password":"http","backup-databases":"{\"postgres\":{},\"redis\":{}}"}'
encrypt_backup "$recipient" <<<"$fixture"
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
for state in '{"_machinekey":"dGVzdA=="}' '{"_machinekey":"dGVzdA==","profile-test":"bad!"}'; do
  echo "$state" >"$base/$identity"
  reject check_seeds "$base" "$spec" "$pin"
done
cp "$root/$identity" "$base/$identity"
mv .sops.yaml policy
reject check_seeds "$base" "$spec" "$pin"
mv policy .sops.yaml
rm "$encrypted"
reject check_seeds "$base" "$spec" "$pin"
other=$(age-keygen 2>/dev/null | age-keygen -y)
encrypt_backup "$other" <<<"$fixture"
reject check_seeds "$base" "$spec" "$pin"
encrypt_backup "$recipient" <<<"$(jq 'del(.["restic-password"])' <<<"$fixture")"
reject check_seeds "$base" "$spec" "$pin"
encrypt_backup "$recipient" <<<"$fixture"
printf 'keys:\n  - &geisha %s\n  - &recovery %s\n' "$other" "$recipient" >.sops.yaml
reject check_seeds "$base" "$spec" "$pin"
