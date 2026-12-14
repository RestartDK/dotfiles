"""Exercise work agent startup and Rex readiness without a real key or GUI."""

import os
import runpy
import shutil
import subprocess
import sys
import tempfile
import time
from pathlib import Path


def wait_for(predicate):
    for _ in range(100):
        if predicate():
            return
        time.sleep(0.1)
    raise AssertionError("timed out waiting for the test agent")


def script(path, body):
    path.write_text(f"#!{shutil.which('bash')}\nset -eu\n{body}\n")
    path.chmod(0o700)


def test(root, start, forward):
    ready = runpy.run_path(forward)["agent_ready"]
    socket = root / "agent.sock"
    keys = [root / "github", root / "titan"]
    public = [key.with_suffix(".pub") for key in keys]
    for key, password in zip(keys, ["", "fixture"]):
        subprocess.run(
            ["ssh-keygen", "-q", "-t", "ed25519", "-N", password, "-f", key],
            check=True,
        )

    # Force the loader to retry before the socket exists.
    script(root / "ssh-agent", 'sleep 0.4; exec "$REAL_AGENT" "$@"')
    env = {
        **os.environ,
        "REAL_AGENT": shutil.which("ssh-agent"),
        "PATH": f"{root}:{os.environ['PATH']}",
        "SSH_AUTH_SOCK": str(root / "unrelated.sock"),
    }
    askpass = root / "askpass"
    for unlock in (False, True):
        # Cancel once, then simulate successful unlock on agent restart.
        script(askpass, 'echo called >> prompts; ' + ("echo fixture" if unlock else "exit 1"))
        agent = subprocess.Popen(
            [*start, socket, *keys, askpass],
            env=env,
            cwd=root,
            stdin=subprocess.DEVNULL,
            start_new_session=True,
        )
        try:
            wait_for(lambda: (root / "prompts").exists() and ready(socket, public[:1]))
            if unlock:
                wait_for(lambda: ready(socket, public))
                assert not ready(socket, [root / "missing.pub"])
            else:
                assert not ready(socket, public)
            assert agent.poll() is None
            assert (root / "prompts").read_text().splitlines() == ["called"]
        finally:
            agent.terminate()
            agent.wait(timeout=5)
        (root / "prompts").unlink()
        assert not ready(socket, public)


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as directory:
        test(Path(directory).resolve(), sys.argv[2:], sys.argv[1])
