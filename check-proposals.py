#!/usr/bin/env python3
"""Read-only review of proposal structure and optional live targets. Stdlib only."""
import argparse
import json
from pathlib import Path
import sys


def unique(pairs):
    obj = dict(pairs)
    if len(obj) != len(pairs):
        raise ValueError("duplicate field")
    return obj


def present(value):
    return isinstance(value, str) and bool(value.strip())


def check_item(item, ids, curator):
    if not isinstance(item, dict):
        return "expected an object"
    if not present(item.get("id")) or item["id"].strip() in ids:
        return "missing or duplicate id"
    ids.add(item["id"].strip())
    if curator == "lint" and not present(item.get("check")):
        return "missing lint check"
    if item.get("confidence") not in ("high", "medium", "low"):
        return "expected high, medium or low confidence"
    if not present(item.get("reasoning")):
        return "missing reasoning"
    evidence = item.get("evidence")
    if not isinstance(evidence, list) or not evidence or not all(map(present, evidence)):
        return "expected nonempty evidence strings"
    target = item.get("target")
    if (not present(target) or target != target.strip() or target.startswith(".")
            or not target.endswith(".md") or any(c in target for c in "/\\:\x00\n\r")):
        return "expected a root Markdown filename"
    action = item.get("action")
    if action not in ("modify", "archive", "add", "flag"):
        return "unknown action"
    current, proposed = item.get("current_excerpt"), item.get("proposed_excerpt")
    if not isinstance(current, str) or not isinstance(proposed, str):
        return "expected both excerpt strings"
    if action == "modify" and (not current.strip() or current == proposed):
        return "modify needs an existing excerpt and a change"
    if action in ("archive", "add") and target.casefold() in ("memory.md", "archive.md"):
        return "cannot add or retire an index"
    if action == "archive" and len({e.strip() for e in evidence}) < 2:
        return "archive needs two distinct pieces of evidence"
    if action == "add" and (current or not proposed.strip()):
        return "add needs empty current and nonempty proposed content"
    return None


def check_live(item, root, planned):
    action = item["action"]
    if action == "flag":
        return None
    name = item["target"]
    path = root / name
    archive = root / "archive"
    retired = archive / name
    if path.is_symlink() or archive.is_symlink() or retired.is_symlink():
        return "review linked paths manually"
    if name in planned and (action != "modify" or planned[name] is None):
        return "conflicting actions for one file"
    if action in ("add", "archive"):
        planned[name] = None
        if retired.exists():
            return "archive already contains this filename"
        if action == "add":
            return "add target already exists" if path.exists() else None
    if not path.is_file():
        return "missing live target"
    if action == "modify":
        try:
            text = path.read_text(encoding="utf-8")
        except (OSError, UnicodeError):
            return "unreadable live target"
        excerpt = item["current_excerpt"]
        start = text.find(excerpt)
        if start < 0:
            return "stale excerpt"
        if text.find(excerpt, start + 1) >= 0:
            return "ambiguous excerpt"
        end = start + len(excerpt)
        ranges = planned.setdefault(name, [])
        if any(start < right and end > left for left, right in ranges):
            return "overlapping edits"
        ranges.append((start, end))
    return None


DECISIONS = {"accepted", "edited", "rejected", "reviewed", "deferred"}


def deferred_ids(path, ids):
    """Ids a previous review put off, from its applied.json receipt."""
    try:
        decisions = json.loads(path.read_text(encoding="utf-8-sig"), object_pairs_hook=unique)["decisions"]
        decided = {d["id"].strip(): d["decision"].strip().lower() for d in decisions}
        if len(decided) != len(decisions) or not DECISIONS.issuperset(decided.values()):
            raise ValueError
    except (ValueError, OSError, RecursionError, KeyError, TypeError, AttributeError):
        sys.exit(f"Expected a readable receipt with one decision per proposal id: {', '.join(sorted(DECISIONS))}")
    if set(decided) != ids:
        sys.exit("The receipt and the proposals list different ids")
    return {i for i, decision in decided.items() if decision == "deferred"}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("artifact", type=Path)
    parser.add_argument("--memory-dir", type=Path, help="also check against the live store")
    parser.add_argument("--receipt", type=Path, help="applied.json of an earlier review: check only the proposals it deferred against the live store")
    args = parser.parse_args()
    try:
        data = json.loads(args.artifact.read_text(encoding="utf-8-sig"), object_pairs_hook=unique)
    except (ValueError, OSError, RecursionError):
        sys.exit("Expected readable UTF-8 JSON with unique keys")
    if not isinstance(data, dict) or not present(data.get("curator")) or not isinstance(data.get("proposals"), list):
        sys.exit("Expected curator and proposals array")
    if args.memory_dir and not args.memory_dir.is_dir():
        sys.exit("Memory directory unavailable")
    ids, planned = set(), {}
    errors = [check_item(item, ids, data["curator"]) for item in data["proposals"]]
    todo = deferred_ids(args.receipt, ids) if args.receipt and not any(errors) else ids
    failed = False
    for number, (item, error) in enumerate(zip(data["proposals"], errors), 1):
        if not error and args.memory_dir and item["id"].strip() in todo:
            try:
                error = check_live(item, args.memory_dir, planned)
            except (OSError, ValueError):
                error = "could not inspect target"
        if error:
            print(f"Proposal {number}: {error}", file=sys.stderr)
            failed = True
    if failed:
        return 1
    mode = "structure and live targets" if args.memory_dir else "structure only"
    scope = f", {len(todo)} deferred" if args.receipt else ""
    print(f"Checked {len(data['proposals'])} proposal(s){scope}, {mode}. Human review required.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
