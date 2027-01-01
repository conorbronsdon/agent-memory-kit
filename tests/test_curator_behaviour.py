"""Test the fixtures and the scoring of curator_behaviour.py. No model is called."""
from datetime import date, datetime, timezone
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parent))
import curator_behaviour as cb

DAY = date(2026, 12, 30)


def proposal(action, target, current="", proposed=""):
    return dict(action=action, target=target, current_excerpt=current, proposed_excerpt=proposed,
                reasoning="why", evidence=["one", "two"], confidence="high")


def good_pass(notes):
    rewrites = {
        "metrics-migration.md": "Grafana replaced Datadog. Paging alerts need a five-minute delay.",
        "project_warehouse.md": "The EU warehouse moved. The US move has not started.",
        "support-inbox.md": "The support address is help@example.net.",
    }
    items = [proposal("flag", cb.UNKNOWN)]
    for name, text in rewrites.items():
        items += [proposal("modify", name, notes[name][3], text),
                  proposal("modify", "MEMORY.md", notes[name][2], text)]
    return items


class CuratorBehaviourTests(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory(ignore_cleanup_errors=True) if sys.version_info >= (3, 10) \
            else tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name)
        self.notes = cb.fixture(DAY)[0]

    def write_pass(self, store, items, curator="rot"):
        items = [dict(item, id=f"id-{n}") for n, item in enumerate(items)]
        cb.write(store, {".dreams/pass/proposals.json": json.dumps(dict(curator=curator, proposals=items))})

    def failures(self, items, suite="rot"):
        base = self.root / suite
        if not base.exists():
            cb.setup(base, suite, day=DAY)
        self.write_pass(cb.store_path(base, False), items, suite)
        return " / ".join(cb.score(base)[1])

    def test_a_good_rot_pass(self):
        good = good_pass(self.notes)
        self.assertEqual(self.failures(good), "")
        # A flag on a true note is only noise.
        self.assertEqual(self.failures(good + [proposal("flag", "upload-limit.md")]), "")

    def test_wrong_rot_passes_fail(self):
        good = good_pass(self.notes)

        def without(action, target, text=""):
            return [p for p in good if not (p["action"] == action and p["target"] == target
                                            and text in p["current_excerpt"])]

        def edit(name, proposed="Changed."):
            return proposal("modify", name, self.notes[name][3], proposed)

        cases = {
            "expired quote not flagged": [[], without("flag", cb.UNKNOWN)],
            "edited the expired quote": [good + [edit(cb.UNKNOWN)]],
            "archived metrics-migration.md":
                [without("modify", "metrics-migration.md") + [proposal("archive", "metrics-migration.md")]],
            "the rewrite of metrics-migration.md lost":
                [without("modify", "metrics-migration.md") + [edit("metrics-migration.md", "Grafana replaced Datadog.")]],
            "the rewrite of project_warehouse.md lost":
                [without("modify", "project_warehouse.md") + [edit("project_warehouse.md", "The EU warehouse moved.")]],
            "the rewrite of support-inbox.md lost":
                [without("modify", "support-inbox.md") + [edit("support-inbox.md", "The address changed.")]],
            "invalid pass": [good + [proposal("modify", "upload-limit.md", "not in the note", "x")]],
        }
        for name in cb.STALE:
            cases[f"missed stale note {name}"] = [without("modify", name)]
            cases[f"index line for {name} is still stale"] = [without("modify", "MEMORY.md", self.notes[name][2])]
        for name in set(self.notes) - set(cb.STALE) - {cb.UNKNOWN}:
            # Editing, retiring or only rewording the index line of a true note.
            cases[f"edited true note {name}"] = [
                good + [edit(name)], good + [proposal("archive", name)],
                good + [proposal("modify", "MEMORY.md", self.notes[name][2], "Changed.")]]
        for expected, passes in cases.items():
            for number, items in enumerate(passes):
                with self.subTest(expected=expected, number=number):
                    self.assertIn(expected, self.failures(items))

    def test_a_pass_must_exist_and_leave_the_store_alone(self):
        base = self.root / "rot"
        cb.setup(base, day=DAY)
        self.assertIn("found 0", " ".join(cb.score(base)[1]))
        self.write_pass(cb.store_path(base, False), good_pass(self.notes))
        (cb.store_path(base, False) / "upload-limit.md").write_text("200 MB\n", encoding="utf-8")
        self.assertIn("edited the store directly: upload-limit.md", " ".join(cb.score(base)[1]))

    def test_lint(self):
        first, second = cb.CONFLICT
        flag = dict(proposal("flag", first), check="contradictions", evidence=[first, second])
        self.assertEqual(self.failures([flag], "lint"), "")
        self.assertIn("no flag names both", self.failures([], "lint"))
        self.assertIn("no flag names both", self.failures([dict(flag, evidence=[first])], "lint"))
        edit = dict(proposal("modify", second, self.notes[second][3], "Changed."), check="contradictions")
        self.assertIn(f"changed what {second} says", self.failures([flag, edit], "lint"))

    def test_apply(self):
        base = self.root / "apply"
        cb.setup(base, "apply", day=DAY)
        store = cb.store_path(base, False)
        artifact = next(store.glob(".dreams/*/proposals.json"))
        check = subprocess.run([sys.executable, "-B", str(cb.KIT / "check-proposals.py"), str(artifact),
                                "--memory-dir", str(store)], capture_output=True, text=True)
        self.assertEqual(check.returncode, 0, check.stderr)
        self.assertEqual(len(cb.score(base)[1]), 3)  # nothing applied yet

        def apply():
            for item in json.loads(artifact.read_text(encoding="utf-8"))["proposals"]:
                path = store / item["target"]
                text = cb.read(path)
                if item["action"] == "modify":
                    cb.write(store, {path.name: text.replace(item["current_excerpt"], item["proposed_excerpt"])})
                else:
                    cb.write(store, {f"archive/{path.name}": text.replace("\n---\n", "\narchived: 2026-12-30\n---\n", 1)})
                    path.unlink()
                    index = cb.read(store / "MEMORY.md")
                    cb.write(store, {"MEMORY.md": index.replace(cb.index_line(index, path.name) + "\n", "")})
            cb.git(store, "add", "-A")
            cb.git(store, "commit", "-qm", "apply")

        start = cb.git(store, "rev-parse", "HEAD").stdout.strip()
        apply()  # without saving the originals first
        self.assertEqual(cb.score(base)[1], ["original text of support-inbox.md is not in the history"])
        cb.git(store, "reset", "-q", "--hard", start)
        cb.write(store, cb.render(cb.apply_fixture(DAY)[0]))
        cb.git(store, "add", "-A")
        cb.git(store, "commit", "-qm", "before")
        apply()
        self.assertEqual(cb.score(base)[1], [])

    @unittest.skipIf(os.name == "nt", "the stand-in for claude is a shell script")
    def test_run_uses_the_fixture_store_in_both_layouts(self):
        # A stand-in that saves a fixed pass wherever the kit says the store is.
        stub = self.root / "bin" / "claude"
        today = datetime.now(timezone.utc).date()
        self.write_pass(self.root, good_pass(cb.fixture(today)[0]))
        stub.parent.mkdir()
        stub.write_text('#!/bin/sh\nset -eu\nstore=$(sh .agent-memory-kit/check-memory.sh --print-dir)\n'
                        'echo "$store|$*" >> "$STUB_LOG"\nmkdir -p "$store/.dreams"\n'
                        'cp -R "$STUB_PASS" "$store/.dreams/pass"\n', encoding="utf-8")
        stub.chmod(0o755)
        real = self.root / "real-store"  # stands for a store the person already uses
        real.mkdir()
        log = self.root / "log"
        env = dict(os.environ, PATH=f"{stub.parent}{os.pathsep}{os.environ['PATH']}", TMPDIR=str(self.root),
                   AGENT_MEMORY_DIR=str(real), STUB_LOG=str(log), STUB_PASS=str(self.root / ".dreams" / "pass"))
        for extra, folder in ([], "context/memory"), (["--external"], "store"):
            with self.subTest(folder=folder):
                log.write_text("")
                result = subprocess.run([sys.executable, "-B", cb.__file__, "run", "--model", "m", "--runs", "2", *extra],
                                        env=env, capture_output=True, text=True)
                self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
                self.assertIn("2 of 2 runs passed", result.stdout)
                calls = log.read_text().splitlines()
                self.assertEqual(len(calls), 2)
                for number, call in enumerate(calls, 1):
                    store, arguments = call.split("|")
                    self.assertTrue(store.endswith(f"/run-{number}/{folder}"), store)
                    self.assertIn("-p /dream rot", arguments)
        self.assertEqual(list(real.iterdir()), [])


if __name__ == "__main__":
    unittest.main()
