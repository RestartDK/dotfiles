#!/usr/bin/env bash
set -euo pipefail

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
stage=$work/stage
runtime=$work/runtime
mkdir "$stage" "$runtime"
runner=$1

# Model only the GitHub HTTP boundary. Refuse credentials on the command line.
curl() {
  local header
  IFS= read -r header
  [[ $* != *fixture* && $header == 'Authorization: Bearer fixture_'* ]] || return 1
  case ${!#} in
  */actions/runners/registration-token)
    [[ $header == 'Authorization: Bearer fixture_admin' && $* == *'--request POST'* ]] || return 1
    printf '%s' '{"token":"one_job"}'
    ;;
  */actions/runners)
    [[ $header == 'Authorization: Bearer fixture_admin' ]] || return 22
    printf '200:'
    ;;
  */dotfiles-private/contents/default.nix)
    case $header in
    *fixture_private) printf '200:2099-01-01 00:00:00 UTC' ;;
    *fixture_soon) printf '200:%s' "$(date -u -d tomorrow '+%F %T UTC')" ;;
    *) return 22 ;;
    esac
    ;;
  *) return 1 ;;
  esac
}
export -f curl
invoke() {
  local result=0
  bash "$runner" "$runtime" "$1" "$stage" >"$work/log" 2>&1 || result=$?
  if grep -Eq 'fixture_|one_job' "$work/log"; then exit 1; fi
  test "$result" -eq "$2"
}

printf 'fixture_admin' >"$stage/runnerRegistrationToken"
printf 'fixture_private' >"$stage/runnerAccessToken"
invoke check 0
test -z "$(ls -A "$runtime")"
invoke refresh 0
test "$(<"$runtime/nix.conf")" = 'access-tokens = github.com=fixture_private'
test "$(stat -c %a "$runtime/runner-pat")" = 600
test "$(stat -c %a "$runtime/nix.conf")" = 440
test "$(<"$runtime/status")" = ok
invoke register 0
test "$(<"$runtime/registration")" = one_job
test "$(stat -c %a "$runtime/registration")" = 600

printf 'fixture_denied' >"$stage/runnerAccessToken"
invoke refresh 22
printf 'fixture_private\nextra-setting = true' >"$stage/runnerAccessToken"
invoke refresh 1
test "$(<"$runtime/nix.conf")" = 'access-tokens = github.com=fixture_private'
printf 'fixture_soon' >"$stage/runnerAccessToken"
printf 'fixture_invalid' >"$stage/runnerRegistrationToken"
invoke refresh 22
invoke register 0
test "$(<"$runtime/status")" = ok
printf 'fixture_admin' >"$stage/runnerRegistrationToken"
invoke refresh 0
grep -q '^Private input PAT expires ' "$runtime/status"
test "$(<"$runtime/nix.conf")" = 'access-tokens = github.com=fixture_soon'
