#!/usr/bin/env bash
# The agent stays in the foreground under launchd. Its loader runs only once
# per agent process, so cancelling the unlock never causes a prompt loop.
set -euo pipefail

export SSH_AUTH_SOCK="$1"
github_key="$2"
titan_key="$3"
askpass="$4"

load_keys() {
  # ssh-add exits 2 until the agent accepts connections. An empty agent
  # returns 1, which is exactly what we expect on startup.
  for ((attempt = 0; attempt < 100; attempt++)); do
    if ssh-add -l >/dev/null 2>&1 || [[ $? == 1 ]]; then
      SSH_ASKPASS_REQUIRE=never ssh-add -q "$github_key" </dev/null ||
        echo "Could not load the GitHub identity" >&2
      if ! ssh-add -T "$titan_key.pub" >/dev/null 2>&1; then
        SSH_ASKPASS="$askpass" SSH_ASKPASS_REQUIRE=force ssh-add -q "$titan_key" </dev/null ||
          echo "Titan key still locked. Unlock it with an interactive Titan login." >&2
      fi
      return
    fi
    sleep 0.1
  done
  echo "Timed out waiting for the work SSH agent" >&2
  return 1
}

if [[ -S "$SSH_AUTH_SOCK" ]]; then
  rm -f "$SSH_AUTH_SOCK"
fi
load_keys &
exec ssh-agent -D -a "$SSH_AUTH_SOCK"
