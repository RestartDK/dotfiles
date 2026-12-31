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

state="$HOME/Library/Application Support/Spaceman/workspace-state.json"
[[ -f $state ]] || exit 0
live=$(spaceman ctl debug)
layout=$(spaceman config get layout)
scroll=0
if [[ $SENDER == mouse.scrolled ]]; then
  scroll=${NAME#ws.}
  scroll=${scroll%%.*}
fi
rows=$(jq -r --argjson screens "$2" --argjson live "$live" --arg layout "$layout" \
  --argjson scroll "$scroll" --argjson delta "${SCROLL_DELTA:-0}" -f "$CONFIG_DIR/workspaces.jq" "$state")
if [[ $SENDER == mouse.scrolled ]]; then
  if [[ -n $rows ]]; then exec spaceman ctl switch "$rows"; fi
  exit 0
fi
[[ -n $rows ]] || exit 0

args=()
frequency=0
while read -r display ws occupied mode mixed; do
  item=ws.$display.$ws
  if [[ $mixed == true ]]; then frequency=1; fi
  if [[ $occupied == false && ! $ws =~ ^[1-5]$ && $mode == - ]]; then
    args+=(--set "$item" drawing=off)
    continue
  fi
  icon=$ws
  if [[ $ws == 10 ]]; then icon=0; fi
  color=0xff$1
  click="spaceman ctl switch $ws"
  if [[ $mode != - ]]; then
    # Match Omarchy's Workspaces.qml. Use tint, not extra glyphs, for
    # Spaceman's rotated split and fullscreen variants.
    case $mode in
    floating) icon=󰔶 ;;
    columns | rows) icon=󰝥 ;;
    tiled | fullscreen) icon=󱓻 ;;
    esac
    if [[ $mode == rows || $mode == fullscreen ]]; then color=0xff$3; fi
    if [[ $ws =~ ^[0-9]+$ ]]; then click="spaceman ctl switch $ws && spaceman ctl layout"; fi
  elif [[ $occupied == false ]]; then
    color=0x80$1
  fi
  args+=(--set "$item" drawing=on icon="$icon" icon.color="$color" click_script="$click")
done <<<"$rows"
sketchybar "${args[@]}" --set workspaces update_freq="$frequency"
