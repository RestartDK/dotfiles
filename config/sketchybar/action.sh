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
  config=$HOME/.config/omarchy-bar/weather-location
  selected=
  if [[ -f $config ]]; then selected=$(<"$config"); fi
  if [[ -s $cache && ! $config -nt $cache ]]; then
    units=$(defaults read org.omarchy.bar weather.imperial 2>/dev/null || true)
    if report=$(jq -er --arg selected "$selected" --arg units "$units" '
      select(.selection == $selected) |
      (if $units == "" then .imperial else $units == "1" end) as $us |
      (.place + (if $selected == "" then " (approximate IP)" else "" end)) as $place |
      .current_condition[0] |
      (if $us then "\(.temp_F)°F (feels like \(.FeelsLikeF)°F)" else "\(.temp_C)°C (feels like \(.FeelsLikeC)°C)" end) as $temp |
      (if $us then "\(.windspeedMiles) mph" else "\(.windspeedKmph) km/h" end) as $wind |
      "\($place): \(.weatherDesc[0].value), \($temp). Humidity \(.humidity)%, wind \($wind)."
    ' "$cache"); then
      exec osascript -e 'on run argv' -e 'display notification (item 1 of argv) with title "Weather"' -e 'end run' "$report"
    fi
  fi
  ;;
esac
export PATH="$PATH:/etc/profiles/per-user/$USER/bin"
exec omarchy-bar
