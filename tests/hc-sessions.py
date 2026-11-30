import json
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

HOOK = Path(os.environ.get("HC_SESSION_HOOK", Path(__file__).resolve().parents[1] / "config/agents/hc-session.py"))

class SessionHook(unittest.TestCase):
    def call(self, event, provider="claude", address="tfixture", missing=False, failure=False):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            log = root / "labels.json"
            executable = root / "hc"
            executable.write_text(f"#!{sys.executable}\nimport json, os, sys\nfrom pathlib import Path\nPath(os.environ['LABEL_LOG']).write_text(json.dumps(sys.argv[1:]))\nsys.exit({1 if failure else 0})\n")
            executable.chmod(0o700)
            env = {"PATH": "/nonexistent" if missing else directory, "LABEL_LOG": str(log)}
            if address:
                env["HC_TERMINAL_ID"] = address
            result = subprocess.run([sys.executable, str(HOOK), provider], input=json.dumps(event), text=True, capture_output=True, env=env, check=False)
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertEqual(json.loads(result.stdout), {})
            return json.loads(log.read_text()) if log.exists() else None

    def test_publishes_only_own_validated_session(self):
        for provider in ("claude", "codex"):
            self.assertEqual(self.call({"session_id": "123-abc"}, provider), ["label", "tfixture", provider + ".session.id=123-abc"])

    def test_non_hc_and_unknown_provider_are_noops(self):
        self.assertIsNone(self.call({"session_id": "123"}, address=""))
        self.assertIsNone(self.call({"session_id": "123"}, provider="other"))

    def test_invalid_external_ids_cannot_become_arguments(self):
        for session in ("--help", "-", "abc\n", "abc;echo x", "", None, ["abc"]):
            self.assertIsNone(self.call({"session_id": session}))
        self.assertIsNone(self.call([]))

    def test_unavailable_or_failing_hc_does_not_break_agent_start(self):
        self.assertIsNone(self.call({"session_id": "123"}, missing=True))
        self.assertIsNotNone(self.call({"session_id": "123"}, failure=True))

if __name__ == "__main__":
    unittest.main()
