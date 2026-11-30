#!/usr/bin/env bash
set -euo pipefail

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
skills=${SKILLS_ROOT:-$root/config/agents/skills}
lock=${SKILLS_LOCK:-$root/config/agents/.skill-lock.json}

fail() {
  printf 'FAIL: %s\n' "$*" >&2
  exit 1
}

jq -e '.skills | type == "object"' "$lock" >/dev/null 2>&1 || fail "lock is not readable as a skill lock: $lock"

while IFS= read -r file; do
  fail "$(basename "$file") is a file, skills live in directories"
done < <(find "$skills" -mindepth 1 -maxdepth 1 -type f)

while IFS= read -r dir; do
  name=$(basename "$dir")
  case $name in
  .system | synced) continue ;;
  esac
  [ -f "$dir/SKILL.md" ] || fail "$name is neither .system, the synced drop area, nor a skill"
done < <(find "$skills" -mindepth 1 -maxdepth 1 -type d)

mapfile -t vendored < <(jq -r '.skills | keys[]' "$lock")
for name in "${vendored[@]}"; do
  [ -f "$skills/$name/SKILL.md" ] || fail "lock lists $name, missing from $skills"
done

authored=0
for dir in "$skills"/*/; do
  name=$(basename "$dir")
  case $name in
  .system) continue ;;
  esac
  if ! jq -e --arg n "$name" '.skills[$n]' "$lock" >/dev/null; then
    authored=$((authored + 1))
  fi
done

printf 'skills: %s vendored, %s authored, layout ok\n' "${#vendored[@]}" "$authored"
python3 "${HC_SESSIONS_TEST:-$root/tests/hc-sessions.py}"
node --test "${HC_EXTENSION_TEST:-$root/tests/hc-session.test.mjs}"
