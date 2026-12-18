#!/usr/bin/env bash
set -euo pipefail

# Public fixture pin for the all-zero Ed25519 seed.
encoded() {
  {
    head -c32 /dev/zero | tr '\000' "$1"
    printf '%s' "$2" | base64 --decode
  } | base64 -w0
}
public=${1#*:}
key="${1%%:*}:$(encoded '\000' "$public")"
printf '%s\n' "$key" >candidate
install-hatchi-cache-key --check candidate
test ! -e cache/secret
mkdir -m700 cache
install-hatchi-cache-key candidate
test "$(<cache/secret)" = "$key"
test "$(stat -c %a cache/secret)" = 600
chmod 644 cache/secret
ln cache/secret previous
install-hatchi-cache-key candidate
test ! cache/secret -ef previous
test "$(stat -c %a cache/secret)" = 600
ln cache/secret installed
install-hatchi-cache-key candidate
test cache/secret -ef installed
for invalid in "other:${key#*:}" "fixture-1:$(encoded x "$public")" \
  "fixture-1:$(encoded x '7jH4PIinEhmm/Pm+4NqbwiYgWI9aFaYUVVNQTflknlw=')" \
  'fixture-1:bad-base64' "${key:0:36}" "$key"$'\nextra' ''; do
  printf '%s' "$invalid" >candidate
  for flag in --check ''; do
    if install-hatchi-cache-key ${flag:+"$flag"} candidate >output 2>&1; then exit 1; fi
    if [[ -n $invalid ]] && grep -Fq -- "$invalid" output; then exit 1; fi
    test "$(<cache/secret)" = "$key"
    test cache/secret -ef installed
  done
done
