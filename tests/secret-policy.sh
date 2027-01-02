#!/usr/bin/env bash
set -euo pipefail

reject() {
  if geisha-secrets "$@" >output 2>&1; then
    echo "Unexpected policy acceptance at line ${BASH_LINENO[0]}" >&2
    exit 1
  fi
  if grep -q 'synthetic-plaintext' output; then
    echo 'Policy printed rejected content' >&2
    exit 1
  fi
}

recipient() {
  age-keygen 2>/dev/null | age-keygen -y
}

# The policy check sees only public keys. Test admin decryption separately.
work=$(mktemp -d)
cd "$work"
export HOME=$work
git init -q
host=modules/hosts/srv-geisha
file=$host/services/compl-ai.yaml
mkdir -p "$host/services"
printf '# Geisha → services\n' >"$host/services/example.nix"
geisha-secrets check
age-keygen -pq=false -o admin-key 2>/dev/null
a=$(age-keygen -y admin-key)
d=$(recipient)
reject init "$a" "$d"
reject init "${a%?}0x"
geisha-secrets init "$a"
b=$(awk '$2 == "&geisha" {print $3}' .sops.yaml)
[[ -n $b && $a != "$b" ]]
reject init "$d"
reject edit ../backup
geisha-secrets check

printf 'password: synthetic-plaintext\n' >"$host/.env"
reject check
mv "$host/.env" "$host/host.key"
reject check
mv "$host/host.key" "$file"
reject check
git add .sops.yaml "$file"
sops encrypt "$file" >encrypted
SOPS_AGE_KEY_CMD="cat $work/admin-key" sops decrypt --input-type yaml --output-type yaml encrypted | cmp - "$file"
cp encrypted "$file"
geisha-secrets check
reject check --staged
git add "$file"
printf 'plaintext: synthetic-plaintext\n' >>"$file"
reject check
geisha-secrets check --staged

sed "s/$b/$d/g" encrypted >"$file"
reject check
sed '/^sops:/a\    extra: synthetic-plaintext' encrypted >"$file"
reject check
{
  printf 'password: synthetic-plaintext\n'
  cat encrypted
} >"$file"
reject check
cp encrypted "$host/backup.yaml"
rm "$file"
reject check
rm "$host/backup.yaml"
sed -i "s/$b/$d/g" .sops.yaml
reject check
sed -i "s/$d/$b/g" .sops.yaml
cp encrypted "$file"
printf 'creation_rules: []\n' >>.sops.yaml
reject check
rm .sops.yaml
reject check
