#!/usr/bin/env bash
set -eu

state=${XDG_STATE_HOME:-$HOME/.local/state}/omarchy-bar
umask 077
case $NAME in
time)
  formats=('%A %H:%M' '%A %l:%M %p' '%A %H:%M:%S' '%A %l:%M:%S %p' '%H:%M' '%l:%M %p'
    '%a %e %b %H:%M' '%a %e %b %l:%M %p' '%e %B W%V %Y' '%Y-%m-%d %H:%M')
  index=0
  if [[ -s $state/clock ]]; then read -r index <"$state/clock"; fi
  if [[ $SENDER == cycle_clock ]]; then
    index=$(((index + 1) % ${#formats[@]}))
    mkdir -p "$state"
    printf '%d\n' "$index" >"$state/clock"
  fi
  frequency=5
  if [[ ${formats[index]} == *%S* ]]; then frequency=1; fi
  text=$(date "+${formats[index]}")
  exec sketchybar --set time update_freq="$frequency" --set '/^clock\..*/' icon="${text//  / }"
  ;;
forecast)
  set -o pipefail
  cache=$HOME/.cache/omarchy-bar
  mkdir -p "$cache"
  config=$HOME/.config/omarchy-bar/weather-location
  # An empty or absent selection uses wttr.in's approximate IP lookup.
  selected=
  if [[ -f $config ]]; then selected=$(<"$config"); fi
  query=${selected%%$'\t'*}
  location=$(jq -nr --arg q "$query" '$q | @uri | gsub("%2C"; ",")')
  temp=$(mktemp "$cache/forecast.XXXXXXXX")
  trap 'rm -f "$temp"' EXIT
  if curl -fsS --max-time 8 "https://wttr.in/$location?format=j1" |
    jq -e --arg selected "$selected" '
      .nearest_area[0] as $area |
      $area.country[0].value as $country |
      $area.areaName[0].value as $city |
      select(.current_condition[0] | .weatherCode and .temp_C and .temp_F) |
      select(($city | length) > 0 and ($country | length) > 0 and (.weather | length) > 0) |
      .selection = $selected |
      # Coordinate lookups often return a neighborhood rather than the chosen city.
      .place = (($selected | split("\t")[1]) //
                (if $selected | endswith(", " + $country) then $selected else "\($city), \($country)" end)) |
      .imperial = ($country | ascii_downcase | IN("us","usa","united states","united states of america","liberia","myanmar","burma"))
    ' >"$temp" && [[ -s $temp ]]; then
    refreshed=true
  else
    refreshed=false
  fi
  active=
  if [[ -f $config ]]; then active=$(<"$config"); fi
  [[ $active == "$selected" ]] || exit 0
  if [[ $refreshed == true && ! $config -nt $temp ]]; then mv "$temp" "$cache/weather.json"; fi
  if [[ ! -s $cache/weather.json || $config -nt $cache/weather.json ]] ||
    ! code=$(jq -er --arg selected "$selected" 'select(.selection == $selected) | .current_condition[0].weatherCode' "$cache/weather.json"); then
    sketchybar --set '/^weather\..*/' icon=󰼯
    exit 0
  fi
  case $code in
  113) icon= ;;
  116) icon= ;;
  143 | 248 | 260) icon= ;;
  176 | 263 | 353) icon= ;;
  179 | 227 | 230 | 323 | 326 | 368) icon= ;;
  182 | 185 | 281 | 284 | 311 | 314 | 317 | 320 | 350 | 362 | 365 | 374 | 377) icon= ;;
  200 | 386 | 389 | 392 | 395) icon= ;;
  266 | 293 | 296 | 299 | 302 | 305 | 308 | 356 | 359) icon= ;;
  329 | 332 | 335 | 338 | 371) icon= ;;
  *) icon= ;;
  esac
  sketchybar --set '/^weather\..*/' icon="$icon"
  exit 0
  ;;
power)
  battery=$(pmset -g batt)
  [[ $battery =~ ([0-9]+)% ]] || exit 0
  percent=${BASH_REMATCH[1]}
  index=$((percent / 10))
  if ((index > 9)); then index=9; fi
  if [[ $battery == *'AC Power'* ]]; then
    icons=(󰢜 󰂆 󰂇 󰂈 󰢝 󰂉 󰢞 󰂊 󰂋 󰂅)
    plugged=1
  else
    icons=(󰁺 󰁻 󰁼 󰁽 󰁾 󰁿 󰂀 󰂁 󰂂 󰁹)
    plugged=0
  fi
  if [[ $SENDER == toggle_percent ]]; then
    mkdir -p "$state"
    if [[ -e $state/percent ]]; then rm "$state/percent"; else touch "$state/percent"; fi
  fi
  if [[ $SENDER == routine || $SENDER == power_source_change || $SENDER == forced ]]; then
    history="$HOME/Library/Caches/omarchy-bar/power.tsv"
    mkdir -p "${history%/*}"
    printf '%s\t%d\t%d\n' "$(date +%s)" "$percent" "$plugged" >>"$history"
    if (($(wc -l <"$history") > 3000)); then
      tail -n 2880 "$history" >"$history.new" && mv "$history.new" "$history"
    fi
  fi
  show=off
  if [[ -e $state/percent ]]; then show=on; fi
  exec sketchybar --set power icon="${icons[index]}" label="$percent%" label.drawing="$show"
  ;;
bluetooth)
  icon=$(system_profiler SPBluetoothDataType -json | jq -r '.SPBluetoothDataType[0] |
      if .controller_properties.controller_state != "attrib_on" then "󰂲"
      elif (.device_connected | length) > 0 then "󰂱" else "󰂯" end')
  ;;
network)
  interface=$(scutil --nwi | awk '/^ *en[0-9]+ :/ { print $1; exit }')
  case $interface in
  en0) icon=󰤨 ;;
  en*) icon=󰈀 ;;
  *) icon=󰤮 ;;
  esac
  ;;
audio)
  if [[ $SENDER == mouse.scrolled ]]; then exec bash "$CONFIG_DIR/action.sh"; fi
  volume=$(osascript -e 'set v to get volume settings' -e 'if output muted of v then return 0' -e 'return output volume of v')
  if ((volume >= 67)); then
    icon=
  elif ((volume >= 34)); then
    icon=
  elif ((volume > 0)); then
    icon=
  else icon=; fi
  ;;
esac
sketchybar --set "$NAME" icon="$icon"
