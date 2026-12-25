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
            body = subject + "\n\nProduct-Note-RU: Текст прокручивается плавно.\nProduct-Note-EN: Scrolling is smooth.\n"
            self.assertEqual(notes.notes_for(subject, body, "abc"),
                             (kind, ("Текст прокручивается плавно.", "Scrolling is smooth.")))

    def test_invalid_messages(self):
        for subject in ("fix: missing note", "unknown: change", "plain message"):
            with self.assertRaises(ValueError):
                notes.notes_for(subject, subject, "abc")
        for trailers in ("Product-Note-RU: Текст.", "Product-Note-EN: Text.",
                         "Product-Note-RU: Текст.\nProduct-Note-EN: Text.\nProduct-Note-EN: Duplicate."):
            with self.assertRaises(ValueError):
                notes.notes_for("fix: change", "fix: change\n\n" + trailers, "abc")
        self.assertEqual(notes.notes_for("chore(release): bump", "chore(release): bump", "abc"),
                         ("chore", None))

    def test_legacy_note(self):
        self.assertEqual(notes.notes_for("fix: old", "fix: old\n\nProduct-Note: Старое.", "abc"),
                         ("fix", ("Старое.", None)))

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
                          "feat(home): add releases", "-m", "Product-Note-RU: На главной видны новые релизы.\nProduct-Note-EN: New releases appear on Home.")
                notes.git("commit", "--allow-empty", "-qm", "chore(release): bump")
                result = notes.changelog("v1.0.0", "HEAD")
                self.assertIn("### Новые возможности", result)
                self.assertIn("## English", result)
                self.assertIn("New releases appear on Home.", result)
                self.assertIn("На главной видны новые релизы.", result)
                self.assertNotIn("bump", result)
            finally:
                os.chdir(previous)


if __name__ == "__main__":
    unittest.main()
