#!/usr/bin/env bash
set -euo pipefail
umask 077
runtime=$1
shift

runners=https://api.github.com/repos/RestartDK/dotfiles/actions/runners
private=https://api.github.com/repos/RestartDK/dotfiles-private/contents/default.nix
read_pat() {
  pat=$(<"$1")
  pat=${pat%$'\r'}
  if [[ ! $pat =~ ^[a-zA-Z0-9_]+$ ]]; then
    echo "Invalid GitHub credential: ${1##*/}" >&2
    exit 1
  fi
}

github() {
  # The header goes through stdin, never argv. Do not follow redirects.
  printf 'Authorization: Bearer %s\n' "$pat" |
    curl --disable --silent --show-error --fail --max-time 20 --header @- "$@"
}

publish() (
  tmp=$(mktemp "$runtime/.new.XXXXXXXX")
  trap 'rm -f -- "$tmp"' EXIT
  cat >"$tmp"
  if [[ ${2:-} == readable ]]; then
    chgrp --reference="$runtime" "$tmp"
    chmod 0440 "$tmp"
  fi
  mv -fT "$tmp" "$runtime/$1"
)

if [[ $1 == register ]]; then
  read_pat "$runtime/runner-pat"
  token=$(github --request POST "$runners/registration-token" | jq -erj '.token | strings | select(length > 0)')
  printf '%s' "$token" | publish registration
  exit 0
fi

stage=$2
warnings=()
check_access() {
  local response expiry
  response=$(github --output /dev/null --write-out '%{http_code}:%header{github-authentication-token-expiration}' "$1")
  if [[ $response != 200:* ]]; then
    echo "$2: unexpected GitHub response" >&2
    exit 1
  fi
  expiry=${response#*:}
  if [[ -n $expiry ]]; then
    expiry=$(date -u -d "$expiry" +%s)
    if ((expiry <= $(date -u +%s) + 14 * 86400)); then
      warnings+=("$2 expires $(date -u -d "@$expiry" +%F)")
    fi
  fi
}
read_pat "$stage/runnerRegistrationToken"
check_access "$runners" 'Runner registration PAT'
registration=$pat
read_pat "$stage/runnerAccessToken"
check_access "$private" 'Private input PAT'
if ((${#warnings[@]})); then printf '%s\n' "${warnings[@]}" >&2; fi
if [[ $1 == refresh ]]; then
  printf '%s' "$registration" | publish runner-pat
  printf 'access-tokens = github.com=%s\n' "$pat" | publish nix.conf readable
  printf '%s\n' "${warnings[@]:-ok}" | publish status readable
fi
