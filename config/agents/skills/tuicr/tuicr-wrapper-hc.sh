#!/usr/bin/env bash
set -euo pipefail

if [[ "${1:-}" == "-h" || "${1:-}" == "--help" ]]; then
  printf 'Usage: %s [repository]\nOpens tuicr in its own hc terminal and native Herdr tab.\n' "$0"
  exit 0
fi
: "${HC_TERMINAL_ID:?Run inside an hc terminal}"
command -v hc >/dev/null
command -v jq >/dev/null
command -v tuicr >/dev/null
directory=$(cd "${1:-.}" && pwd)
address=""
cleanup() {
  if [[ -n "$address" ]]; then
    hc kill "$address" >/dev/null 2>&1 || true
    hc rm "$address" >/dev/null 2>&1 || true
  fi
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
launched=$(hc run --bg --no-notify --cwd "$directory" tuicr)
address=$(printf '%s\n' "$launched" | jq -er '.address')
app_home=${HERDR_APP_HOME:-${SCATTER_APP_HOME:-}}
if [[ -n "$app_home" ]]; then export HERDR_APP_HOME="$app_home"; fi
displayed=false
if command -v herdr-app >/dev/null && [[ -n "$app_home" || -z "${HC_SESSION:-}" || "${HC_SESSION:-}" == "main" || "${HC_SESSION:-}" == "default" ]]; then
  ui=$(herdr-app status 2>/dev/null) || ui=""
  pane=$(herdr-app ls 2>/dev/null | jq -er '.spaces[] | select(.active) | .tabs[] | select(.active) | .terminals[0].pane // empty') || pane=""
  if [[ -n "$pane" ]]; then
    ready=true
    if [[ "$(printf '%s\n' "$ui" | jq -r '.layout // empty')" == "scatter" ]]; then
      herdr-app "do" scatter.focus-terminal >/dev/null 2>&1 || ready=false
    fi
    if "$ready" && herdr-app "do" pane.focus "$(jq -cn --arg pane "$pane" '{pane:$pane}')" >/dev/null 2>&1 &&
      herdr-app "do" terminal.keep "$(jq -cn --arg terminal "$address" '{terminal:$terminal,place:"tab"}')" >/dev/null 2>&1; then
      displayed=true
    fi
  fi
fi
if ! "$displayed"; then
  printf 'Review terminal: %s. Attach with hc attach %s\n' "$address" "$address"
fi
while :; do
  result=$(hc wait "$address")
  if [[ "$(printf '%s\n' "$result" | jq -r '.ended')" == "true" ]]; then
    status=$(printf '%s\n' "$result" | jq -er '.exit_code // 1')
    exit "$status"
  fi
done
