#!/usr/bin/env python3
import json
import os
import re
import subprocess
import sys

address = os.environ.get("HC_TERMINAL_ID")
provider = sys.argv[1] if len(sys.argv) > 1 else ""
if address and provider in ("claude", "codex"):
    try:
        event = json.load(sys.stdin)
        session = event.get("session_id") if isinstance(event, dict) else None
        if isinstance(session, str) and re.fullmatch(r"[a-zA-Z0-9][a-zA-Z0-9-]*", session):
            result = subprocess.run(
                ["hc", "label", address, f"{provider}.session.id={session}"],
                capture_output=True, text=True, timeout=3, check=False,
            )
            if result.returncode:
                print("hc session reference was not published.", file=sys.stderr)
    except (ValueError, OSError, subprocess.TimeoutExpired):
        print("hc session reference was not published.", file=sys.stderr)
print("{}")
