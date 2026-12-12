import json
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

KIT = Path(__file__).resolve().parents[1]
EXAMPLES = KIT / "examples"


class ProposalTests(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name)
        self.note = self.root / "private note.md"
        self.note.write_text("private contents\n", encoding="utf-8")
        self.item = dict(id="test-1", action="modify", target=self.note.name,
                         current_excerpt="private", proposed_excerpt="", confidence="medium",
                         evidence=["private input"], reasoning="private reason")

    def run_check(self, path, root):
        result = subprocess.run([sys.executable, KIT / "check-proposals.py", path,
                                 "--memory-dir", root], text=True, capture_output=True)
        self.assertNotIn("private", result.stdout + result.stderr)
        self.assertNotIn("Traceback", result.stderr)
        return result

    def check(self, *items):
        path = self.root / "proposals.json"
        path.write_text(json.dumps(dict(curator="rot", proposals=items)), encoding="utf-8")
        before = {p: p.read_bytes() for p in self.root.iterdir() if p.is_file()}
        result = self.run_check(path, self.root)
        self.assertEqual(before, {p: p.read_bytes() for p in self.root.iterdir() if p.is_file()})
        return result

    def test_example_targets(self):
        for name, root in [("lint-pass", EXAMPLES / "lint-pass"), ("dream-pass", EXAMPLES)]:
            result = self.run_check(EXAMPLES / name / "proposals.json", root / "memory")
            self.assertEqual(result.returncode, 0, result.stderr)

    def test_valid_deletion_flag_and_empty_pass(self):
        self.assertEqual(self.check(self.item).returncode, 0)
        self.assertEqual(self.check().returncode, 0)
        flag = dict(self.item, action="flag", confidence="low", target="absent.md")
        self.assertEqual(self.check(flag).returncode, 0)

    def test_malformed(self):
        for field, values in dict(evidence=[None, [], [" "], "private"], action=["move", None],
                                  target=["../private.md", "/private.md", "other\\private.md"],
                                  confidence=["flag"], reasoning=[""], current_excerpt=[""]).items():
            for value in values:
                with self.subTest(field=field, value=value):
                    self.assertEqual(self.check(dict(self.item, **{field: value})).returncode, 1)
        self.assertIn("duplicate id", self.check(self.item, self.item).stderr)
        path = self.root / "bad.json"
        path.write_text('{"curator":"rot","proposals":[],"proposals":[]}', encoding="utf-8")
        self.assertEqual(self.run_check(path, self.root).returncode, 1)

    def test_changed_ambiguous_or_overlapping(self):
        other = dict(self.item, id="two", current_excerpt="ate contents")
        self.assertIn("overlapping", self.check(self.item, other).stderr)
        other["current_excerpt"] = "contents"
        self.assertEqual(self.check(self.item, other).returncode, 0)
        self.note.write_text("updated", encoding="utf-8")
        self.assertIn("stale", self.check(self.item).stderr)
        self.note.write_text("private private", encoding="utf-8")
        self.assertIn("ambiguous", self.check(self.item).stderr)

    def test_archive_collision_and_add(self):
        archive = dict(self.item, action="archive", evidence=["one", "one "])
        self.assertIn("two distinct", self.check(archive).stderr)
        archive["evidence"] = ["one", "two"]
        self.assertEqual(self.check(archive).returncode, 0)
        (self.root / "archive").mkdir()
        (self.root / "archive" / self.note.name).touch()
        self.assertIn("archive already", self.check(archive).stderr)
        self.assertIn("index", self.check(dict(archive, target="MEMORY.md")).stderr)
        add = dict(self.item, action="add", current_excerpt="", proposed_excerpt="new")
        self.assertEqual(self.check(add).returncode, 1)
        self.assertEqual(self.check(dict(add, target="new.md")).returncode, 0)
