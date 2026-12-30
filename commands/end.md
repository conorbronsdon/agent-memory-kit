---
name: end
description: End a session — log what happened and propose durable memory updates
allowed-tools: Read, Bash, Write, Edit
---

# /end — Close Session

Capture the session: write the episodic log, update active state, and propose 0–2 durable memories. Capture only — deep curation belongs to `/dream`.

## 1. Auto-extract the session summary

Scan the **full conversation** top to bottom and extract automatically — don't wait to be asked.

> **Scope guard (optional but recommended).** If you keep separate personal and work contexts, filter here. Log only the items that belong to *this* context. When in doubt, leave it out — a missing entry is fixable, a leaked entry causes drift.

Extract:

- **Topics covered** — what was worked on (tool calls, file edits, discussion).
- **Decisions made** — anything concluded or chosen, *with the rationale*, not just the choice.
- **Rejected alternatives** — for each real decision, what else was considered and why it lost. If a bug was fixed, the wrong theory tried first. This "failed hypothesis" record is what stops a future session from repeating the same wrong starting point.
- **State changes** — priorities that shifted, threads that opened or closed, blockers that resolved.
- **Open threads** — unfinished items or things waiting on someone else.
- **Next actions** — what needs to happen before or at the next session.

Present the summary for a quick confirmation before writing. Goal: a fresh session tomorrow should read `state/current.md` alone and know exactly where things stand.

## 2. Write the session log

Run `date +%Y-%m-%d` for TODAY and `date +%H:%M` for TIME. Append to `sessions/{TODAY}.md` (create with a `# Session Log: {TODAY}` header if new):

```markdown
## Session: {TIME}

### Topics
- {topic}

### Decisions
- {decision}

### Open Threads
- {thread}

### Next Actions
- {action}
```

## 3. Update state

**Always update `state/current.md`:**
- Add new open threads; remove completed items.
- Adjust priorities if anything shifted.
- Mark touched items with `*(updated M/D)*`.
- Update the "Last updated" date.

`state/current.md` is for **context and attention, not scheduling**. Keep volatile schedule data (dates, numbers that change) in its source of truth and reference it, don't copy it here.

## 4. Log decisions (if any, and if you keep a decision log)

If a real decision was made this session and a `state/decisions.md` exists, append a row. The rot curator reads `state/decisions.md` as strong evidence that something happened, so a logged decision is exactly what lets a later `/dream` pass catch a memory that has gone stale against it. This is the load-bearing reason to keep the log.

```markdown
| {TODAY} | {decision} | {context / rationale} | {rejected alternatives} |
```

Only log decisions a future session needs to know about: source-of-truth changes, strategy pivots, scope calls, tool or process choices. Skip the trivial ones. Fill the **rejected alternatives** column when there was a real branch point (what else was on the table and why it lost, or the wrong theory you tried first). Leave it blank when there was only one obvious option. The non-chosen paths are the failed-hypothesis record that stops a future session from re-litigating a path already ruled out.

If you don't keep a decision log, skip this step. The kit doesn't scaffold `state/decisions.md` by default, but the curator uses it when it's there.

## 5. Propose durable memory updates

Scan the session for patterns worth preserving **across all sessions** (not just this repo's state). Propose **0–2** additions or edits to memory.

Good candidates:
- Environment quirks or tool behaviors confirmed this session.
- Workflow preferences expressed ("always do X," "never do Y") — capture the *why*.
- Debugging solutions that will recur.
- Stable facts about projects, people, or processes.

Bad candidates:
- Session-specific context (what was worked on today — that's the session log's job).
- Anything already in `CONTEXT.md` or state files.
- Unverified conclusions from a single observation.

**Friction-point check:** before proposing, ask — *was there a friction point this session a memory entry would have prevented?* A tool you re-learned, an error you've hit before, a convention you re-inferred. If yes, write the entry. Repeating a preventable mistake is a system failure.

Present proposals inline, then wait:

```
MEMORY PROPOSALS:
- [proposed addition/edit 1]
- [proposed addition/edit 2]
(Reply "save" to apply, or skip)
```

Resolve `$MEMORY_DIR` once for this session. From the context root run `sh .agent-memory-kit/check-memory.sh --print-dir`. It uses `$AGENT_MEMORY_DIR` when set, then `./memory`, then Claude Code's store for this repository. If it fails, report its message. Never silently switch to a different store.

On "save" follow `.agent-memory-kit/memory-format.md`. Check for an existing detail file before adding a one-line index entry in `$MEMORY_DIR/MEMORY.md`. From the context root run `sh .agent-memory-kit/check-memory.sh "$MEMORY_DIR"` after changes. Report a cutoff and propose a shorter hook or consolidation. Preserve facts until a change is approved. If nothing qualifies, skip silently.

Then commit the saved notes, so a later curator pass can archive or revert them. Set the Bash array `paths` to the memory-relative files you just wrote, including `MEMORY.md`. The first line stops when the store is not its own Git repository. In that case say the notes are saved but have no history, and don't commit them anywhere else.

```bash
[ -z "$(git -C "$MEMORY_DIR" rev-parse --show-prefix 2>/dev/null || echo none)" ] &&
git --literal-pathspecs -C "$MEMORY_DIR" add -- "${paths[@]}" &&
git --literal-pathspecs -C "$MEMORY_DIR" commit --only -m "end: save memories" -- "${paths[@]}"
```

## 6. Quick drift check (only if sessions run in parallel)

If you ever run two agent sessions against the same context at once, a memory write from one can clobber the other's. Check the context history with `git log --oneline --all --since="6 hours ago"` and the separate memory history with `git -C "$MEMORY_DIR" log --oneline --all --since="6 hours ago"`.

- If a parallel commit touched a file this session also edited (especially anything under `memory/` or `state/`), flag the possible conflict and wait for the user before fixing anything: "Parallel session also edited {file}, check for conflicts."
- No parallel commits, or you only run one session at a time? Skip silently, don't mention this step.

This is a fast spot-check, not a full reconcile. It exists because memory is the one thing two sessions both want to write.

## 7. Git safety check (do not skip)

For the context repository only, run `git status` and `git log @{u}..HEAD --oneline 2>/dev/null`.

- **Uncommitted changes:** show the list, ask before committing. Never stage credentials or `.env`.
- **Unpushed context commits:** show how many, ask to push. Never push the memory repository.
- **Clean and pushed:** skip silently.

If the user declines to commit, note it under Open Threads in the session log.

## 8. Confirm

Two lines: what was logged, and the top open thread or next action. Keep it short.

> If the terminal closes without `/end`, nothing is lost — git commits are the episodic backstop and `/start` catches gaps next session.
