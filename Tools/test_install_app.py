import os
from pathlib import Path
import subprocess
import tempfile
import unittest

SCRIPT = Path(__file__).with_name("install_app.sh").resolve()


class InstallTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.apps = self.root / "Applications"
        self.apps.mkdir()
        self.source = self.root / "source.app"
        self.source.mkdir()
        (self.source / "version").write_text("new")
        self.target = self.apps / "Riffvelio.app"
        self.bin = self.root / "bin"
        self.bin.mkdir()
        self.log = self.root / "calls"
        commands = {
            "ditto": '/bin/cp -R "$1" "$2"',
            "codesign": 'exit "${SIGN_STATUS:-0}"',
            "osascript": 'if [[ "${SCRIPT_FAIL:-}" == yes ]]; then exit 1; fi; if [[ "$2" == *"to quit"* ]]; then touch "$CALL_LOG.quit"; fi; echo "$1 $2" >> "$CALL_LOG"; if [[ "$2" == *"is running"* ]]; then if [[ -e "$CALL_LOG.quit" ]]; then echo false; else echo "${RUNNING:-false}"; fi; fi',
            "open": 'echo "open $1" >> "$CALL_LOG"',
            "mv": 'if [[ "${FAIL_MOVE:-}" == yes && "$1" == */Riffvelio.app && "$2" == */Riffvelio.app ]]; then exit 1; fi; /bin/mv "$@"',
        }
        for name, body in commands.items():
            path = self.bin / name
            path.write_text("#!/bin/bash\n" + body + "\n")
            path.chmod(0o755)
        self.env = dict(os.environ, PATH=f"{self.bin}:/usr/bin:/bin", CALL_LOG=str(self.log))

    def run_install(self, mode, **env):
        return subprocess.run(
            ["/bin/bash", str(SCRIPT), mode, str(self.source), str(self.apps)],
            env=dict(self.env, **env), capture_output=True, text=True,
        )

    def existing(self):
        self.target.mkdir()
        (self.target / "version").write_text("old")

    def test_install_and_collision(self):
        self.assertEqual(self.run_install("install").returncode, 0)
        self.assertEqual((self.target / "version").read_text(), "new")
        self.assertNotEqual(self.run_install("install").returncode, 0)
        self.assertFalse(self.log.exists())

    def test_update(self):
        self.existing()
        self.assertEqual(self.run_install("update").returncode, 0)
        self.assertEqual((self.target / "version").read_text(), "new")
        self.assertIn("open ", self.log.read_text())

    def test_update_legacy_installation(self):
        legacy = self.apps / "Riff.app"
        legacy.mkdir()
        (legacy / "version").write_text("old")
        self.assertEqual(self.run_install("update", RUNNING="true").returncode, 0)
        self.assertFalse(legacy.exists())
        self.assertEqual((self.target / "version").read_text(), "new")
        self.assertIn("local.riff.desktop", self.log.read_text())

    def test_running_app_is_quit_before_update(self):
        self.existing()
        self.assertEqual(self.run_install("update", RUNNING="true").returncode, 0)
        calls = self.log.read_text()
        self.assertLess(calls.index("to quit"), calls.index("open "))

    def test_failed_running_check_preserves_existing(self):
        self.existing()
        self.assertNotEqual(self.run_install("update", SCRIPT_FAIL="yes").returncode, 0)
        self.assertEqual((self.target / "version").read_text(), "old")

    def test_failed_validation_preserves_existing(self):
        self.existing()
        self.assertNotEqual(self.run_install("update", SIGN_STATUS="1").returncode, 0)
        self.assertEqual((self.target / "version").read_text(), "old")
        self.assertFalse(self.log.exists())

    def test_missing_update_target(self):
        self.assertNotEqual(self.run_install("update").returncode, 0)
        self.assertFalse(self.target.exists())

    def test_rollback_on_failed_move(self):
        self.existing()
        self.assertNotEqual(self.run_install("update", FAIL_MOVE="yes").returncode, 0)
        self.assertEqual((self.target / "version").read_text(), "old")


if __name__ == "__main__":
    unittest.main()
