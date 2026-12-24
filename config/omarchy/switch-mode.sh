# shellcheck shell=bash
# Nix supplies the host's palette names and the cover path.
case "$1" in
light) theme=$LIGHT_THEME ;;
dark) theme=$DARK_THEME ;;
*) exit 1 ;;
esac

# Reapplying the same Omarchy theme cycles its wallpaper.
current="$HOME/.local/state/omarchy/current/theme.name"
if [[ -f $current && $(<"$current") == "$theme" ]]; then
  exit 0
fi

reveal() {
  if [[ -S $socket ]] && kill -0 "$cover_pid" 2>/dev/null; then
    echo reveal | socat - "UNIX-CONNECT:$socket"
  fi
  wait "$cover_pid" || true
}

# The socket appears once every display has its still. A sleeping display
# must not hold up the switch or show a late capture.
if [[ -n ${HYPRLAND_INSTANCE_SIGNATURE:-} && $(omarchy-shell lock isLocked) == false ]]; then
  socket="$XDG_RUNTIME_DIR/hypr/$HYPRLAND_INSTANCE_SIGNATURE/theme-cover.sock"
  [[ ! -S $socket ]] || rm -f -- "$socket"
  quickshell -n -p "$THEME_COVER" </dev/null >/dev/null 2>&1 &
  cover_pid=$!
  for _ in {1..30}; do
    [[ -S $socket ]] && break
    kill -0 "$cover_pid" 2>/dev/null || break
    sleep 0.02
  done
  if [[ -S $socket ]]; then
    trap reveal EXIT
  else
    kill "$cover_pid" 2>/dev/null || true
    wait "$cover_pid" || true
  fi
fi

OMARCHY_THEME_SYNC_FROM=local OMARCHY_THEME_WAIT=1 omarchy theme set "$theme"
