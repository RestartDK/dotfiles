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

# Only public keys survive the pipeline. No identity is available to the check.
work=$(mktemp -d)
cd "$work"
export HOME=$work
git init -q
host=modules/hosts/srv-geisha
file=$host/services/compl-ai.yaml
mkdir -p "$host/services"
printf '# Geisha → services\n' >"$host/services/example.nix"
geisha-secrets check
a=$(age-keygen -pq=false 2>/dev/null | age-keygen -y)
b=$(recipient)
c=$(recipient)
d=$(recipient)
reject init "$a" "$a" "$b"
reject init "$a" "$b" "${c%?}0x"
geisha-secrets init "$a" "$b" "$c"
reject init "$a" "$b" "$d"
geisha-secrets check

printf 'password: synthetic-plaintext\n' >"$host/.env"
reject check
mv "$host/.env" "$host/host.key"
reject check
mv "$host/host.key" "$file"
reject check
git add .sops.yaml "$file"
sops encrypt "$file" >encrypted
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
cp encrypted "$file"
printf 'creation_rules: []\n' >>.sops.yaml
reject check
rm .sops.yaml
reject check
