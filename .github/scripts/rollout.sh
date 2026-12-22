#!/usr/bin/env bash
set -euo pipefail

[[ $GITHUB_REPOSITORY == RestartDK/dotfiles && $GITHUB_EVENT_NAME == workflow_run ]]
[[ $REVISION =~ ^[0-9a-f]{40}$ && $TARGET =~ ^srv-[a-z0-9-]+$ ]]
[[ $GROUP == homelab || $GROUP == vps ]]
repo="repos/$GITHUB_REPOSITORY"

case $1 in
check)
  head=$(gh api "$repo/commits/main" --jq .sha)
  if [[ $head != "$REVISION" || $(git rev-parse HEAD) != "$REVISION" ]]; then
    echo 'Skipping superseded revision.'
    exit 0
  fi
  ./bin/traitor plan "$GROUP" | jq -er --arg host "$TARGET" '
    .[$host] | if . == null then error("target outside group")
    elif .action == "deploy" then "output=" + .output else "output=" end
  ' >>"$GITHUB_OUTPUT"
  ;;
record)
  [[ $(git rev-parse HEAD) == "$REVISION" ]]
  [[ $SYSTEM_OUTPUT =~ ^/nix/store/[a-z0-9]{32}-nixos-system-$TARGET-[^/[:space:]]+$ ]]
  id=$(jq -n --arg ref "$REVISION" --arg host "$TARGET" --arg output "$SYSTEM_OUTPUT" '{
      ref:$ref, environment:("nixos-" + $host), task:"nixos-verified",
      auto_merge:false, required_contexts:[], payload:{output:$output}
    }' | gh api --method POST "$repo/deployments" --input - --jq .id)
  [[ $id =~ ^[1-9][0-9]*$ ]]
  gh api --method POST "$repo/deployments/$id/statuses" -f state=success -F auto_inactive=false --silent
  ;;
*) exit 2 ;;
esac
