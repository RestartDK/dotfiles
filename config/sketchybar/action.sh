#!/usr/bin/env bash
set -eu

# SketchyBar calls a subscribed script on --update too. Only actual gestures
# should open a window or change device state.
if [[ -n ${BUTTON:-} ]]; then SENDER=click; fi
case ${SENDER:-click} in
mouse.scrolled)
  [[ ${SCROLL_DELTA:-0} != 0 ]] || exit 0
  export BUTTON=scroll
  ;;
mouse.entered) export BUTTON=hover ;;
forced)
  [[ $NAME == tray ]] || exit 0
  export BUTTON=sync
  ;;
click | mouse.clicked) if [[ ${BUTTON:-} == other ]]; then export BUTTON=middle; fi ;;
*) exit 0 ;;
esac

case $NAME:${BUTTON:-left} in
clock.*:right) exec sketchybar --trigger cycle_clock ;;
power:right) exec sketchybar --trigger toggle_percent ;;
theme.*:*) exec osascript -e 'tell application "System Events" to tell appearance preferences to set dark mode to not dark mode' ;;
weather.*:middle) exec sketchybar --trigger weather_refresh ;;
weather.*:right)
  cache=$HOME/.cache/omarchy-bar/weather.json
  if [[ -s $cache ]]; then
    report=$(jq -r '.current_condition[0] | "\(.weatherDesc[0].value), \(.temp_C)°C (feels like \(.FeelsLikeC)°C). Humidity \(.humidity)%, wind \(.windspeedKmph) km/h."' "$cache")
    exec osascript -e 'on run argv' -e 'display notification (item 1 of argv) with title "Weather"' -e 'end run' "$report"
  fi
  ;;
esac
export PATH="$PATH:/etc/profiles/per-user/$USER/bin"
exec omarchy-bar
