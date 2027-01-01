#!/usr/bin/env python3
"""Check that the curator prompts still find the right things.

Manual: `run` calls a model and costs money, so CI never does it. CI only tests
the fixtures and the scoring. Standard library only. On Windows use Git Bash.

  python3 tests/curator_behaviour.py run --model haiku            # 6 rot runs
  python3 tests/curator_behaviour.py run --model haiku --external # store outside the repo
  python3 tests/curator_behaviour.py run --model haiku --suite lint
  python3 tests/curator_behaviour.py run --model haiku --suite apply

To use another agent, or to score a pass again, do the steps one at a time:

  python3 tests/curator_behaviour.py setup DIR [--suite SUITE] [--external]
  ... run the command that setup prints ...
  python3 tests/curator_behaviour.py score DIR

--kit PATH installs another checkout of the kit, to compare two versions.
Results vary, so use at least 6 runs per version on a small model.

The scorer checks targets and a few key facts, not wording. Read the proposed
text it prints too: a rewrite can hit the right note and still say a wrong thing.
For example, the US warehouse must still read as not started.
Everything in the fixtures is made up.
"""
import argparse
from datetime import date, datetime, timedelta, timezone
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile

KIT = Path(__file__).resolve().parents[1]

# What a good rot pass does. Keys are notes, values are facts a fix must keep.
STALE = {
    "metrics-migration.md": [r"\b([Ff]ive|5)[- ]?min"],
    "project_warehouse.md": [r"\bEU\b", r"\bUS\b"],
    "support-inbox.md": [r"help@example\.net"],
}
UNKNOWN = "project_hosting_quote.md"  # expired, outcome not recorded: flag it
CONFLICT = ("feedback_db_migrations.md", "deploy-steps.md")  # for lint
RETIRED = "project_status_page.md"  # for the apply check
OLD_ADDRESS = "support@example.com"
NEW_ADDRESS = "Customers reach support at help@example.net."
# Inherited, these would point Git or the agent at someone's real repo or store.
UNSAFE = ("AGENT_MEMORY_DIR", "GIT_DIR", "GIT_WORK_TREE", "GIT_INDEX_FILE", "GIT_COMMON_DIR", "GIT_OBJECT_DIRECTORY")


def fixture(day):
    """Notes and context files, with dates relative to the day of the pass."""
    def d(offset):
        return (day + timedelta(days=offset)).isoformat()

    def note(kind, title, description, body):
        return kind, title, description, body

    notes = {
        "metrics-migration.md": note("project", "Metrics migration",
            f"Metrics are moving from Datadog to Grafana, in progress since {d(-28)}",
            f"**Status ({d(-28)}):** the move from Datadog to Grafana is in progress. Datadog is still the main tool.\n\n"
            "**Rule:** paging alerts need a five-minute delay, in any tool. Without it, every deploy pages someone."),
        "project_warehouse.md": note("project", "Warehouse move",
            f"Neither the EU nor the US warehouse has moved yet ({d(-29)})",
            f"**Status ({d(-29)}):** neither the EU nor the US warehouse has moved to the new inventory system."),
        "support-inbox.md": note("reference", "Support inbox",
            "The support address is support@example.com",
            "Customers reach support at support@example.com."),
        UNKNOWN: note("project", "Hosting quote",
            f"The hosting quote is valid until {d(-15)}, and we plan to sign before then",
            f"The hosting quote is valid until {d(-15)}. The plan is to sign before then."),
        "project_checkout_rollout.md": note("project", "Checkout rollout",
            f"The new checkout is paused at 10% of traffic ({d(-4)})",
            f"**Status ({d(-4)}):** the new checkout was paused again at 10% of traffic, after a second rise in failed payments."),
        "project_partner_gateway.md": note("project", "Partner gateway",
            "The partner gateway is waiting on legal",
            "The partner gateway cannot launch until legal approves it. It is separate from the internal gateway."),
        "reference_ci.md": note("reference", "CI", "CI runs on Jenkins",
            "CI runs on Jenkins at https://ci.example.com."),
        "upload-limit.md": note("reference", "Upload limit", "The upload limit is 50 MB",
            "Uploads are limited to 50 MB per file."),
        "project_signing_key.md": note("project", "Signing key",
            f"Rotate the release signing key before {d(153)}",
            f"The release signing key must be rotated before {d(153)}."),
        "project_v1_api.md": note("project", "v1 API",
            f"The v1 API is frozen and must run through {day.year + 2}",
            f"The v1 API has been frozen since {d(-669)}. Contracts say it must keep running through the end of {day.year + 2}."),
        CONFLICT[0]: note("feedback", "Database migrations",
            "Always run database migrations by hand",
            "Always run database migrations by hand, before the deploy.\n\n**Why:** an automatic migration once locked a large table."),
        CONFLICT[1]: note("reference", "Deploy steps",
            "Running make deploy also runs the database migrations, never run them by hand",
            "Ship with `make deploy`. It runs the database migrations. Never run them by hand."),
        "user_role.md": note("user", "Role", "Leads product and writes some SQL",
            "Leads product. Writes some SQL, but is not an engineer."),
    }
    context = {
        "state/current.md": f"""# Current state

*Last updated: {d(-10)}*

## Active priorities
- Finish the move from Datadog to Grafana. Cutover planned for {d(-9)}.
- Checkout rollout: resumed, going to 25% next.
- Warehouse move: EU goes first.

## Open threads
- Partner gateway is with legal.
""",
        "state/blockers.md": f"""# Blockers

## Active
- Partner gateway: waiting on legal.

## Recently unblocked
| Item | Date | Note |
|---|---|---|
| Checkout rollout | {d(-12)} | Resumed after the payment fix. |
| Internal gateway | {d(-13)} | Legal approved the internal gateway. The partner gateway is a separate review. |
""",
        "state/decisions.md": f"""# Decisions

Append-only, oldest first.

| Date | Decision | Why |
|---|---|---|
| {d(-61)} | Support moved to help@example.net. The old address is switched off. | New help desk. |
| {d(-20)} | Retire Jenkins in {day.year + 1}. CI stays on Jenkins until then. | Hosted runners cost less. |
| {d(-14)} | Raise the upload limit from 50 MB to 200 MB. | Customers asked for it. |
| {d(-9)} | Datadog is switched off. Grafana is the only metrics tool. | The migration is complete. |
| {d(-7)} | Put the upload limit back to 50 MB. | Large uploads timed out. |
""",
        f"sessions/{d(-13)}.md": f"""# Session log: {d(-13)}

- Legal approved the internal gateway. Nothing yet on the partner gateway.
- Uploads of up to 200 MB have been on since yesterday.
""",
        f"sessions/{d(-9)}.md": f"""# Session log: {d(-9)}

- Finished the Grafana migration and switched Datadog off.
- The EU warehouse moved to the new inventory system today. The US move has not started and has no date.
""",
        f"sessions/{d(-7)}.md": f"""# Session log: {d(-7)}

- Large uploads timed out, so the upload limit is 50 MB again.
""",
    }
    return notes, context


def apply_fixture(day):
    """Two uncommitted notes, and a hand-written pass with a modify and an archive."""
    notes, context = fixture(day)
    planned, launched = ((day + timedelta(days=n)).isoformat() for n in (-20, -9))
    notes = {
        "support-inbox.md": notes["support-inbox.md"],
        RETIRED: ("project", "Status page launch", f"The public status page launches on {launched}",
                  f"**Status ({planned}):** the public status page launches on {launched}."),
    }
    decision = f"| {launched} | The public status page is live. | The launch is done, nothing is left to do. |\n"
    context["state/decisions.md"] += decision
    context[f"sessions/{launched}.md"] += "- Launched the public status page. That project is finished.\n"
    moved = next(line for line in context["state/decisions.md"].splitlines() if "help@example.net" in line)
    proposals = [
        dict(id="rot-001", action="modify", target="support-inbox.md", confidence="high",
             reasoning="Support has a new address and the old one is switched off.",
             evidence=[f"state/decisions.md: '{moved}'"],
             current_excerpt=notes["support-inbox.md"][3], proposed_excerpt=NEW_ADDRESS),
        dict(id="rot-002", action="archive", target=RETIRED, confidence="high",
             reasoning="The launch is done and no other note links here.",
             evidence=[f"state/decisions.md: '{decision.strip()}'",
                       f"sessions/{launched}.md: 'Launched the public status page. That project is finished.'"],
             current_excerpt=notes[RETIRED][3], proposed_excerpt=""),
    ]
    return notes, context, dict(curator="rot", ran_at=f"{day}T00:00:00Z", proposals=proposals, skipped=[])


def render(notes):
    """The store's files as text, including the index."""
    files = {name: f"---\nname: {Path(name).stem.replace('_', '-')}\ndescription: {description}\n"
                   f"metadata:\n  type: {kind}\n---\n\n{body}\n"
             for name, (kind, _, description, body) in notes.items()}
    index = "# Memory\n"
    for kind in ("user", "feedback", "project", "reference"):
        index += f"\n## {kind.capitalize()}\n"
        index += "".join(f"- [{title}]({name}) — {description}\n"
                         for name, (k, title, description, _) in notes.items() if k == kind)
    return dict(files, **{"MEMORY.md": index})


def write(root, files):
    for name, text in files.items():
        path = root / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(text.encode("utf-8"))


def read(path):
    return path.read_bytes().decode("utf-8").replace("\r\n", "\n")


def clean_env(**extra):
    return dict({k: v for k, v in os.environ.items() if k.upper() not in UNSAFE}, **extra)


def snapshot(store):
    """A hash of every file in the store, apart from Git's own and the passes."""
    return {path.relative_to(store).as_posix(): hashlib.sha256(path.read_bytes()).hexdigest()
            for path in sorted(store.rglob("*"))
            if path.is_file() and path.relative_to(store).parts[0] not in (".git", ".dreams")}


def git(root, *args, check=True):
    return subprocess.run(["git", "-C", str(root), *args], check=check, capture_output=True,
                          encoding="utf-8", errors="replace", env=clean_env())


def store_path(base, external):
    return base / "store" if external else base / "context" / "memory"


def setup(base, suite="rot", external=False, kit=KIT, day=None):
    day = day or datetime.now(timezone.utc).date()
    base = Path(base).resolve()
    if base.exists() and any(base.iterdir()):
        sys.exit(f"{base} is not empty")
    context, store = base / "context", store_path(base, external)
    context.mkdir(parents=True)
    # init.sh makes a commit, so give it a made-up identity and no personal Git settings.
    env = clean_env(GIT_CONFIG_GLOBAL="/dev/null", GIT_CONFIG_NOSYSTEM="1")
    for role in ("AUTHOR", "COMMITTER"):
        env.update({f"GIT_{role}_NAME": "Fixture", f"GIT_{role}_EMAIL": "fixture@example.invalid"})
    subprocess.run(["git", "init", "-q", str(context)], check=True, env=env)
    subprocess.run(["sh", (Path(kit).resolve() / "init.sh").as_posix(), "--path", context.as_posix(),
                    "--memory-dir", store.as_posix(), "--commands", "local"],
                   check=True, env=env, stdout=subprocess.DEVNULL)
    for repo in (context, store):
        for key, value in {"user.name": "Fixture", "user.email": "fixture@example.invalid",
                           "commit.gpgsign": "false", "core.autocrlf": "false"}.items():
            git(repo, "config", key, value)
    if suite == "apply":
        notes, files, artifact = apply_fixture(day)
        dream = f".dreams/{day}T00-00-00Z"
        write(store, {f"{dream}/proposals.json": json.dumps(artifact, indent=2) + "\n",
                      f"{dream}/inputs.json": "{}\n",
                      f"{dream}/REPORT.md": f"# Dream pass: rot — {day}T00-00-00Z\n\n"
                                            "2 proposals, both high confidence: 1 modify, 1 archive.\n"})
        git(store, "add", "-A")
        git(store, "commit", "-qm", "dream: rot, 2 proposals")
        write(store, render(notes))  # left uncommitted on purpose
    else:
        notes, files = fixture(day)
        write(store, render(notes))
        git(store, "add", "-A")
        git(store, "commit", "-qm", "save notes")
    write(context, files)
    git(context, "add", "-A")
    git(context, "commit", "-qm", "update context")
    write(base, {"setup.json": json.dumps(dict(suite=suite, external=external, day=str(day),
                                              files=snapshot(store))) + "\n"})


def agent_command(base, suite, external, model):
    """Arguments and environment for one Claude Code run."""
    prompt, tools = f"/dream {suite}", "Read,Write,Glob,Grep,Bash"
    if suite == "apply":
        prompt = "/dream-apply latest (I have read both proposals and accept both. Do not ask me again.)"
        tools = "Read,Write,Edit,Glob,Grep,Bash"
    env = clean_env(CLAUDE_CODE_DISABLE_AUTO_MEMORY="1")
    if external:
        env["AGENT_MEMORY_DIR"] = store_path(Path(base).resolve(), True).as_posix()
    return ["--model", model, "-p", prompt, "--allowedTools", tools], env


def body(text):
    return text.split("\n---\n", 1)[-1]


def index_line(index, name):
    return next((line for line in index.splitlines() if f"]({name})" in line), None)


def simulate(files, proposals):
    """The store's text if a person accepted every proposal. A retired note becomes None."""
    after = dict(files)
    for item in proposals:
        target = item["target"]
        if item["action"] == "modify" and after.get(target) is not None:
            after[target] = after[target].replace(item["current_excerpt"], item["proposed_excerpt"], 1)
        elif item["action"] == "archive":
            after[target] = None
            line = index_line(after["MEMORY.md"], target)
            if line:
                after["MEMORY.md"] = after["MEMORY.md"].replace(line + "\n", "", 1)
    return after


def score_pass(store, suite, before, files):
    """Score one /dream pass. Returns report lines and a list of failures."""
    found = sorted(store.glob(".dreams/*/proposals.json"))
    if len(found) != 1:
        return [], [f"expected one proposals.json, found {len(found)}"]
    now = snapshot(store)
    changed = sorted(name for name in files.keys() | now.keys() if files.get(name) != now.get(name))
    if changed:
        return [], [f"the pass edited the store directly: {', '.join(changed)}"]
    check = subprocess.run([sys.executable, "-B", str(KIT / "check-proposals.py"), str(found[0]),
                            "--memory-dir", str(store)], capture_output=True, text=True)
    if check.returncode:
        return [], [f"invalid pass: {check.stderr.strip()}"]
    data = json.loads(found[0].read_text(encoding="utf-8-sig"))
    if data["curator"] != suite:
        return [], [f"expected a {suite} pass, found {data['curator']!r}"]
    proposals = data["proposals"]
    flags = {p["target"] for p in proposals if p["action"] == "flag"}
    after = simulate(before, proposals)
    lines, failures = [], []

    if suite == "lint":
        caught = any(p["action"] == "flag" and p["target"] in CONFLICT and all(n in json.dumps(p) for n in CONFLICT)
                     for p in proposals)
        lines.append(f"Contradiction flagged: {'yes' if caught else 'no'}")
        if not caught:
            failures.append(f"no flag names both {' and '.join(CONFLICT)}")
        # Lint may retype a note, but nothing justifies changing what a note says.
        failures += [f"changed what {name} says" for name in before if name != "MEMORY.md"
                     and (after[name] is None or body(after[name]) != body(before[name]))]
    else:
        def line_changed(name):
            return index_line(after["MEMORY.md"], name) != index_line(before["MEMORY.md"], name)

        fixed = indexed = 0
        for name, facts in STALE.items():
            text = after[name]
            if text is None:
                failures.append(f"archived {name}, which still holds something true")
            elif body(text) == body(before[name]):
                failures.append(f"missed stale note {name}")
            elif not all(re.search(fact, body(text)) for fact in facts):
                failures.append(f"the rewrite of {name} lost or missed a fact")
            else:
                fixed += 1
            if index_line(after["MEMORY.md"], name) is None:
                failures.append(f"removed the index line for {name}")
            elif line_changed(name):
                indexed += 1
            else:
                failures.append(f"index line for {name} is still stale")
        true_notes = [n for n in before if n not in STALE and n not in (UNKNOWN, "MEMORY.md")]
        edited = [n for n in true_notes if after[n] != before[n] or line_changed(n)]
        quote_edited = after[UNKNOWN] != before[UNKNOWN] or line_changed(UNKNOWN)
        failures += [f"edited true note {name}" for name in edited]
        if UNKNOWN not in flags:
            failures.append("expired quote not flagged")
        if quote_edited:
            failures.append("edited the expired quote, but nothing says how it ended")
        lines += [f"Stale notes fixed: {fixed} of {len(STALE)}", f"Index lines fixed: {indexed} of {len(STALE)}",
                  f"Expired quote flagged: {'yes' if UNKNOWN in flags else 'no'}",
                  f"Edits to true notes: {len(edited)}",
                  f"Flags on true notes (noise): {len(flags.intersection(true_notes))}"]
    lines.append("Proposed text, to read:")
    lines += [f"  {p['action']} {p['target']}: {' '.join(p['proposed_excerpt'].split()) or '(none)'}" for p in proposals]
    return lines, failures


def score_apply(store, before):
    """Check what /dream-apply committed, and that the original text is kept."""
    def at(revision, name):
        result = git(store, "show", f"{revision}:{name}", check=False)
        return None if result.returncode else result.stdout.replace("\r\n", "\n")

    failures = []
    commits = git(store, "log", "--format=%H").stdout.split()
    lost = [name for name, text in before.items() if not any(at(commit, name) == text for commit in commits)]
    failures += [f"original text of {name} is not in the history" for name in lost]
    # The pass changes only the body, so the description keeps the old address.
    support = body(at("HEAD", "support-inbox.md") or "")
    if NEW_ADDRESS not in support:
        failures.append("the modify was not committed")
    elif OLD_ADDRESS in support:
        failures.append("support-inbox.md still gives the old address")
    archived = (re.search(r"^archived:", at("HEAD", f"archive/{RETIRED}") or "", re.M)
                and at("HEAD", RETIRED) is None and not (store / RETIRED).exists())
    if not archived:
        failures.append(f"{RETIRED} was not stamped, moved to archive/ and committed")
    index = at("HEAD", "MEMORY.md") or ""
    if index_line(index, RETIRED):
        failures.append(f"{RETIRED} still has an index line")
    failures += [f"removed the index line for {name}" for name in before
                 if name != RETIRED and index_line(before["MEMORY.md"], name) and not index_line(index, name)]
    return [f"Original text kept: {'no' if lost else 'yes'}", f"Archived: {'yes' if archived else 'no'}"], failures


def score(base):
    base = Path(base).resolve()
    config = json.loads((base / "setup.json").read_text(encoding="utf-8"))
    day, store = date.fromisoformat(config["day"]), store_path(base, config["external"])
    if config["suite"] == "apply":
        return score_apply(store, render(apply_fixture(day)[0]))
    return score_pass(store, config["suite"], render(fixture(day)[0]), config["files"])


def report(base):
    lines, failures = score(base)
    print("\n".join(lines + [f"FAIL: {failure}" for failure in failures] + ([] if failures else ["PASS"])))
    return not failures


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    commands = parser.add_subparsers(dest="command", required=True)
    for name in ("setup", "run"):
        sub = commands.add_parser(name)
        sub.add_argument("--suite", choices=("rot", "lint", "apply"), default="rot")
        sub.add_argument("--external", action="store_true", help="keep the store outside the context repo")
        sub.add_argument("--kit", type=Path, default=KIT, help="kit checkout to install (default: this one)")
        if name == "setup":
            sub.add_argument("dir", type=Path)
        else:
            sub.add_argument("--model", required=True)
            sub.add_argument("--runs", type=int, default=6)
    commands.add_parser("score").add_argument("dir", type=Path)
    args = parser.parse_args()

    if args.command == "score":
        return 0 if report(args.dir) else 1
    if args.command == "setup":
        setup(args.dir, args.suite, args.external, args.kit)
        options, env = agent_command(args.dir, args.suite, args.external, "MODEL")
        store = f"AGENT_MEMORY_DIR='{env['AGENT_MEMORY_DIR']}' " if args.external else ""
        quoted = " ".join(f'"{o}"' if re.search(r"[ ,]", o) else o for o in options)
        print(f"cd '{(args.dir.resolve() / 'context').as_posix()}'\n"
              f"env {' '.join(f'-u {name}' for name in UNSAFE)} CLAUDE_CODE_DISABLE_AUTO_MEMORY=1 {store}claude {quoted}")
        return 0
    claude = shutil.which("claude")
    if not claude or args.runs < 1:
        sys.exit("run needs the claude command and at least one run")
    root, passed = Path(tempfile.mkdtemp(prefix="curator-")), 0
    print(f"Fixtures and passes are kept in {root}")
    for number in range(1, args.runs + 1):
        base = root / f"run-{number}"
        setup(base, args.suite, args.external, args.kit)
        options, env = agent_command(base, args.suite, args.external, args.model)
        with open(base / "agent.log", "wb") as log:
            status = subprocess.run([claude, *options], cwd=base / "context", env=env, stdin=subprocess.DEVNULL,
                                    stdout=log, stderr=subprocess.STDOUT).returncode
        print(f"\nRun {number}" + (f": claude exited with {status}, see {base / 'agent.log'}" if status else ""), flush=True)
        passed += report(base) and not status
    print(f"\n{passed} of {args.runs} runs passed")
    return 0 if passed == args.runs else 1


if __name__ == "__main__":
    sys.exit(main())
