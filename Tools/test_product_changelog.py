import os
from pathlib import Path
import subprocess
import tempfile
import unittest

import product_changelog as notes


class ProductChangelogTests(unittest.TestCase):
    def test_product_notes(self):
        for kind in ("feat", "fix", "perf"):
            subject = f"{kind}(lyrics)!: change scrolling"
            body = subject + "\n\nProduct-Note: Текст прокручивается плавно.\n"
            self.assertEqual(notes.notes_for(subject, body, "abc"),
                             (kind, "Текст прокручивается плавно."))

    def test_invalid_messages(self):
        for subject in ("fix: missing note", "unknown: change", "plain message"):
            with self.assertRaises(ValueError):
                notes.notes_for(subject, subject, "abc")
        self.assertEqual(notes.notes_for("chore(release): bump", "chore(release): bump", "abc"),
                         ("chore", None))

    def test_release_range(self):
        with tempfile.TemporaryDirectory() as folder:
            previous = os.getcwd()
            try:
                os.chdir(folder)
                notes.git("init", "-q")
                notes.git("config", "user.name", "Test")
                notes.git("config", "user.email", "test@example.com")
                notes.git("commit", "--allow-empty", "-qm", "chore: initial")
                notes.git("tag", "v1.0.0")
                notes.git("commit", "--allow-empty", "-qm",
                          "feat(home): add releases", "-m", "Product-Note: На главной видны новые релизы.")
                notes.git("commit", "--allow-empty", "-qm", "chore(release): bump")
                result = notes.changelog("v1.0.0", "HEAD")
                self.assertIn("## Новые возможности", result)
                self.assertIn("На главной видны новые релизы.", result)
                self.assertNotIn("bump", result)
            finally:
                os.chdir(previous)


if __name__ == "__main__":
    unittest.main()
