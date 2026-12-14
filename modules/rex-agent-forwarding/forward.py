"""Keep one native Rex SSH agent forward per session on a trusted host."""

import argparse
import json
import os
import re
import signal
import subprocess
import sys
import time
from pathlib import Path


def agent_ready(agent, required_keys):
    """Match public key blobs, not key comments or the shell's default agent."""
    def public_part(line):
        algorithm, blob, *_ = line.split()
        return algorithm, blob

    if not agent.is_socket():
        return False
    try:
        keys = subprocess.check_output(
            ["ssh-add", "-L"],
            env={**os.environ, "SSH_AUTH_SOCK": str(agent)},
            stderr=subprocess.DEVNULL,
            timeout=5,
        )
        loaded = {public_part(line) for line in keys.splitlines()}
        return bool(loaded) and all(
            public_part(key.read_bytes()) in loaded for key in required_keys
        )
    except (OSError, subprocess.SubprocessError, ValueError):
        return False


def query(rex, *args):
    return json.loads(subprocess.check_output([*rex, *args, "--json"], timeout=20))


def stop(child):
    if child.poll() is None:
        child.send_signal(signal.SIGINT)
        try:
            child.wait(timeout=5)
        except subprocess.TimeoutExpired:
            child.kill()
            child.wait()


def reconcile(rex, agent, children):
    sessions = {s["session_id"] for s in query(rex, "ls")["sessions"]}
    # A second forward takes over the session. Leave another client's live
    # agent alone, but don't let an orphaned tunnel prevent reconnection.
    active = {
        f["session_id"]
        for f in query(rex, "forward", "ls", "--all")["forwards"]
        if f["state"] == "active" and "/rex/agent/" in f.get("listen", "")
    }

    for session, child in list(children.items()):
        if child.poll() is not None or session not in sessions or session not in active:
            stop(children.pop(session))

    for session in sessions - active - children.keys():
        children[session] = subprocess.Popen(
            [*rex, "forward", "ssh-agent", "--session", session, "--agent", agent]
        )


def main():
    parser = argparse.ArgumentParser(prog="rex-agent-forward", description=__doc__)
    parser.add_argument("--host", required=True, help="trusted SSH host alias")
    parser.add_argument("--agent", required=True, type=Path, help="local SSH agent socket")
    parser.add_argument("--interval", type=int, default=30, help="poll seconds (default: 30)")
    parser.add_argument(
        "--require-key",
        action="append",
        type=Path,
        default=[],
        help="wait for this public key in the agent (repeatable)",
    )
    args = parser.parse_args()
    if not re.fullmatch(r"[a-zA-Z0-9][a-zA-Z0-9._-]*", args.host):
        parser.error("--host must be a single SSH host alias")
    if not args.agent.is_absolute():
        parser.error("--agent must be an absolute path")
    if any(not key.is_absolute() or key.suffix != ".pub" for key in args.require_key):
        parser.error("--require-key must be an absolute .pub path")
    if args.interval < 1:
        parser.error("--interval must be positive")

    rex = ["rex", "-S", f"ssh://{args.host}", "--autostart=false"]
    children = {}
    waiting = False
    signal.signal(signal.SIGTERM, signal.default_int_handler)
    try:
        while True:
            if not agent_ready(args.agent, args.require_key):
                if not waiting:
                    print("Waiting for SSH agent identities", file=sys.stderr)
                waiting = True
            else:
                waiting = False
                try:
                    reconcile(rex, args.agent, children)
                except (subprocess.SubprocessError, ValueError) as error:
                    # An unreachable host is not an empty list of sessions.
                    print(error, file=sys.stderr)
            time.sleep(args.interval)
    except KeyboardInterrupt:
        pass
    finally:
        for child in children.values():
            stop(child)


if __name__ == "__main__":
    main()
