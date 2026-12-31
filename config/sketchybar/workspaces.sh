#!/usr/bin/env bash
set -eu

if [[ $NAME == ws.* && $SENDER != mouse.scrolled ]]; then exit 0; fi

if [[ $SENDER == appearance || $SENDER == system_woke ]]; then
  exec sketchybar --reload
fi
if [[ $SENDER == display_change ]]; then
  if [[ $(sketchybar --query displays | jq -c 'map({id: .["arrangement-id"], uuid: .UUID})') != "$2" ]]; then
    exec sketchybar --reload
  fi
  exit 0
fi

# ctl debug knows which workspace each display shows, but only lists visible
# tiles. The saved slots include parked windows in order 1..10, A..Z.
state="$HOME/Library/Application Support/Spaceman/workspace-state.json"
[[ -f $state ]] || exit 0
live=$(spaceman ctl debug)
if [[ $SENDER == mouse.scrolled ]]; then
  display=${NAME#ws.}
  display=${display%%.*}
  # Scroll through displayed numbered slots only. Stop at the ends like Workspaces.qml.
  target=$(jq -r --argjson screens "$2" --argjson live "$live" --argjson id "$display" --argjson delta "$SCROLL_DELTA" '
    ($screens[] | select(.id == $id).uuid) as $uuid |
    ($live.displays[] | select(.id == $uuid).workspace) as $active |
    select($active | type == "number") |
    [range(1;11) as $n | select($n <= 5 or $n == $active or any(.slots[$n-1][]?; .binding.state == "bound")) | $n] |
    .[([0, (index($active) - $delta), length - 1] | sort)[1]] | select(. != $active)
  ' "$state")
  if [[ -n $target ]]; then exec spaceman ctl switch "$target"; fi
  exit 0
fi
args=()
while read -r display ws occupied active; do
  item=ws.$display.$ws
  if [[ $occupied == false && ! $ws =~ ^[1-5]$ && ($ws =~ [A-Z] || $active == false) ]]; then
    args+=(--set "$item" drawing=off)
    continue
  fi
  icon=$ws
  if [[ $ws == 10 ]]; then icon=0; fi
  alpha=ff
  click="spaceman ctl switch $ws"
  if [[ $active == true ]]; then
    icon=󱓻
    if [[ $ws =~ ^[0-9]+$ ]]; then click="spaceman ctl switch $ws && spaceman ctl layout"; fi
  elif [[ $occupied == false ]]; then
    alpha=80
  fi
  args+=(--set "$item" drawing=on icon="$icon" icon.color="0x$alpha$1" click_script="$click")
done < <(jq -r --argjson screens "$2" --argjson live "$live" '
  .slots as $slots | $screens[] as $screen |
  ($live.displays[] | select(.id == $screen.uuid) | .workspace) as $active |
  ("B", "E", "S", "T", range(1;11)) as $ws |
  ($ws | if type == "number" then . - 1 else explode[0] - 65 + 10 end) as $index |
  [$screen.id, $ws, any($slots[$index][]?; .binding.state == "bound"), $active == $ws] | @tsv
' "$state")
if ((${#args[@]})); then sketchybar "${args[@]}"; fi
