"""The changelog decides what .github/workflows/release.yml releases."""
import importlib.util
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location("release_notes", ROOT / ".github" / "release_notes.py")
release_notes = importlib.util.module_from_spec(spec)
spec.loader.exec_module(release_notes)

OLD = "## 1.0.0 (2026-12-31)\n\nFirst.\n"
COMPARE = "https://github.com/conorbronsdon/agent-memory-kit/compare/"


class ReleaseNotes(unittest.TestCase):
    def test_a_dated_top_entry_is_released_with_only_its_own_notes(self):
        version, notes = release_notes.read("# Changelog\n\n## 1.1.0 (2027-02-01)\n\nNew.\n\n" + OLD)
        self.assertEqual(version, "1.1.0")
        self.assertTrue(notes.startswith("New.\n\n### Already using the kit?\n"))
        self.assertIn("git checkout v1.1.0\n", notes)
        self.assertIn("git clone --branch v1.1.0 https://github.com/conorbronsdon/agent-memory-kit.git\n", notes)
        self.assertTrue(notes.endswith(f"\n**Full changes:** {COMPARE}v1.0.0...v1.1.0\n"))
        self.assertNotIn("First.", notes)

    def test_the_compare_link_skips_an_entry_that_was_not_released(self):
        _, notes = release_notes.read("## 1.2.0 (2027-03-01)\n\nNewer.\n\n## 1.1.0\n\nNew.\n\n" + OLD)
        self.assertTrue(notes.endswith(f"{COMPARE}v1.0.0...v1.2.0\n"))

    def test_other_headings_do_not_start_an_entry(self):
        version, notes = release_notes.read("## Unreleased\n\nSoon.\n\n## 1.1.0 (2027-02-01)\n\nNew.\n\n## Notes\n\nMore.\n\n" + OLD)
        self.assertEqual(version, "1.1.0")
        self.assertTrue(notes.startswith("New.\n\n## Notes\n\nMore.\n\n### Already"))

    def test_the_first_entry_has_no_compare_link(self):
        self.assertNotIn("/compare/", release_notes.read(OLD)[1])

    def test_anything_else_is_not_released(self):
        for top, reason in [
            ("## 1.1.0\n\nSoon.\n\n", "1.1.0 has no date"),
            ("## 1.1.0 (2027-02-01)\n\n", "1.1.0 has no notes"),
        ]:
            with self.subTest(top=top):
                self.assertEqual(release_notes.read(top + OLD), ("", reason))
        self.assertEqual(release_notes.read("# Changelog\n"), ("", "the changelog has no entries"))

    def test_this_changelog_has_a_released_entry_or_says_why_not(self):
        version, detail = release_notes.read((ROOT / "CHANGELOG.md").read_text(encoding="utf-8"))
        self.assertTrue(version or detail.endswith("has no date"), detail)


if __name__ == "__main__":
    unittest.main()
