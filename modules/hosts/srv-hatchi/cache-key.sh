#!/usr/bin/env bash
set -euo pipefail
: "${pin:?}" "${dest:?}"

# A Nix signing key contains an Ed25519 seed and a cached public key.
# Verify both halves: checking only the cached half accepts a damaged seed.
check=false
if [[ $1 == --check ]]; then
  check=true
  shift
fi
key=$(<"$1")
key=${key%$'\r'}
encoded=${key#*:}
seed() {
  printf '%s' "$encoded" | base64 --decode | head -c32
}
# RFC 8410 section 10.3: wrap the 32-byte seed as PKCS#8 for OpenSSL.
public=$(
  {
    printf '\x30\x2e\x02\x01\x00\x30\x05\x06\x03\x2b\x65\x70\x04\x22\x04\x20'
    seed
  } | openssl pkey -inform DER -pubout -outform DER | tail -c32 | base64 -w0
)
expected=$({
  seed
  printf '%s' "$public" | base64 --decode
} | base64 -w0)
if [[ ${key%%:*}:$public != "$pin" || $encoded != "$expected" ]]; then
  echo 'Signing key does not match the trusted Hatchi cache key' >&2
  exit 1
fi
if $check; then exit 0; fi

if [[ -f $dest && ! -L $dest && $(stat -c '%a:%u:%g' "$dest") == "600:$EUID:$(id -g)" ]] &&
  printf '%s' "$key" | cmp -s - "$dest"; then
  exit 0
fi
tmp=$(mktemp "$dest.XXXXXX")
trap 'rm -f -- "$tmp"' EXIT
printf '%s' "$key" >"$tmp"
mv -fT "$tmp" "$dest"
