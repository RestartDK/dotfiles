#!/usr/bin/env bash
set -euo pipefail

[[ $GITHUB_REPOSITORY == RestartDK/dotfiles && $GITHUB_EVENT_NAME == workflow_run ]]
[[ $REVISION =~ ^[0-9a-f]{40}$ ]]
[[ $GROUP == homelab || $GROUP == vps ]]
[[ $1 == plan || ${TARGET:-} =~ ^srv-[a-z0-9-]+$ ]]
repo="repos/$GITHUB_REPOSITORY"

last_deployment() {
  local target=$1 records page=1 id state ids
  while :; do
    records=$(gh api "$repo/deployments?environment=nixos-$target&task=nixos-verified&per_page=30&page=$page")
    ids=$(jq -er --arg env "nixos-$target" '
      if type == "array" and all(.[];
        .environment == $env and .task == "nixos-verified" and (.id | type == "number"))
      then map(.id | tostring) | join(" ") else error("invalid deployment history") end
    ' <<<"$records")
    for id in $ids; do
      state=$(gh api "$repo/deployments/$id/statuses?per_page=1" | jq -er '
        if type == "array" then .[0].state // "pending" else error("invalid deployment status") end')
      if [[ $state == success ]]; then
        jq -er --argjson id "$id" '
          .[] | select(.id == $id) | .payload | if type == "string" then fromjson else . end |
          .output | select(test("^/nix/store/[a-zA-Z0-9._+-]+\\z"))
        ' <<<"$records"
        return
      fi
    done
    if [[ $(jq length <<<"$records") -lt 30 ]]; then return 0; fi
    ((page += 1))
  done
}

plan() {
  local hosts target output previous='{}' literal
  hosts=$(nix eval --json --no-update-lock-file ".#deploymentTargets.$GROUP" \
    --apply 'hosts: builtins.filter (name: (builtins.getAttr name hosts).autoDeploy) (builtins.attrNames hosts)' | jq -er 'join(" ")')
  for target in $hosts; do
    [[ $target =~ ^srv-[a-z0-9-]+$ ]]
    output=$(
      set -e
      last_deployment "$target"
    )
    if [[ -n $output ]]; then
      previous=$(jq -c --arg host "$target" --arg output "$output" '.[$host] = $output' <<<"$previous")
    fi
  done
  literal=$(jq -c 'tojson' <<<"$previous")
  nix eval --json --no-update-lock-file .#deploymentPlan \
    --apply "plan: plan { group = \"$GROUP\"; previous = builtins.fromJSON $literal; }"
}

case $1 in
plan | check)
  head=$(gh api "$repo/commits/main" --jq .sha)
  if [[ $head != "$REVISION" || $(git rev-parse HEAD) != "$REVISION" ]]; then
    echo 'Skipping superseded revision.'
    if [[ $1 == plan ]]; then echo 'hosts=[]' >>"$GITHUB_OUTPUT"; fi
    exit 0
  fi
  decision=$(
    set -e
    plan
  )
  if [[ $1 == plan ]]; then
    jq -r '.reasons | to_entries[] | "- \(.key): \(.value)"' <<<"$decision" >>"$GITHUB_STEP_SUMMARY"
    jq -cr '"hosts=" + (.selected | keys | tojson)' <<<"$decision" >>"$GITHUB_OUTPUT"
  else
    jq -er --arg host "$TARGET" '
      if .reasons | has($host) then "output=" + (.selected[$host] // "")
      else error("target outside group") end
    ' <<<"$decision" >>"$GITHUB_OUTPUT"
  fi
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
