"""Keep one native Rex SSH agent forward per session on the work dev host."""

import json
import signal
import subprocess
import sys
import time
from pathlib import Path

REX = ["rex", "-S", "ssh://titan-2", "--autostart=false"]


def query(*args):
    return json.loads(subprocess.check_output([*REX, *args, "--json"], timeout=20))


def stop(child):
    if child.poll() is None:
        child.send_signal(signal.SIGINT)
        try:
            child.wait(timeout=5)
        except subprocess.TimeoutExpired:
            child.kill()
            child.wait()


def reconcile(agent, children):
    sessions = {s["session_id"] for s in query("ls")["sessions"]}
    # A second forward takes over the session. Leave another client's live
    # agent alone, but don't let an orphaned tunnel prevent reconnection.
    active = {
        f["session_id"]
        for f in query("forward", "ls", "--all")["forwards"]
        if f["state"] == "active" and "/rex/agent/" in f.get("listen", "")
    }

    for session, child in list(children.items()):
        if child.poll() is not None or session not in sessions or session not in active:
            stop(children.pop(session))

    for session in sessions - active - children.keys():
        children[session] = subprocess.Popen(
            [*REX, "forward", "ssh-agent", "--session", session, "--agent", agent]
        )


def main(agent):
    children = {}
    signal.signal(signal.SIGTERM, signal.default_int_handler)
    try:
        while True:
            if agent.is_socket():
                try:
                    reconcile(agent, children)
                except (subprocess.SubprocessError, ValueError) as error:
                    # An unreachable host is not an empty list of sessions.
                    print(error, file=sys.stderr)
            time.sleep(30)
    except KeyboardInterrupt:
        pass
    finally:
        for child in children.values():
            stop(child)


if __name__ == "__main__":
    main(Path(sys.argv[1]))
