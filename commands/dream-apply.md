---
name: dream-apply
description: Walk a dream proposal artifact, review each item, apply accepted ones, commit.
allowed-tools: Read, Write, Edit, Bash, AskUserQuestion
---

# /dream-apply — review + apply a curator pass

Background: `.agent-memory-kit/curation.md`. Nothing is auto-applied — every proposal goes through review.

## Usage

```
/dream-apply {ISO-timestamp}
/dream-apply latest        # most recent .dreams/ subdir
```

## 1. Resolve the dream dir

Resolve `$MEMORY_DIR` once for this session. From the context root run `sh .agent-memory-kit/check-memory.sh --print-dir`. It uses `$AGENT_MEMORY_DIR` when set, then `./memory`, then Claude Code's store for this repository. If it fails, report its message. Never silently switch to a different store. `DREAMS_ROOT="$MEMORY_DIR/.dreams"`. If `$ARGUMENTS` is `latest`/empty, pick the most recent subdir (ISO names sort lexically). Else treat `$ARGUMENTS` as the timestamp. If the dir does not exist, list available dreams and stop. Set `TS` to the selected directory name, including when the argument was `latest`.

## 2. Load the artifact

Read `proposals.json` and `REPORT.md`. Stop if either is missing.

If the directory already has an `applied.json` receipt, this pass was reviewed before. Check in this order:

1. If the receipt has uncommitted changes, or was never committed, stop and surface it: an earlier apply did not finish.
2. If a proposal has no decision, or one other than `accepted`, `edited`, `rejected`, `reviewed` or `deferred`, agree with the user what it means and correct the receipt. Never assume a proposal is finished.
3. If no id is `deferred`, say the pass is finished and stop.
4. Otherwise tell the user how many are left and **reopen** the pass: walk only the `deferred` ids in step 4 and never reapply the others.

Confirm `$MEMORY_DIR` (the store containing `.dreams/`) is the root of its own local Git checkout. Record the current HEAD and status before editing. Leave unrelated changes untouched.

Set `DREAM_DIR="$DREAMS_ROOT/$TS"`. Before any edits run
`python3 .agent-memory-kit/check-proposals.py "$DREAM_DIR/proposals.json" --memory-dir "$MEMORY_DIR"`
from the context root. When reopening, add `--receipt "$DREAM_DIR/applied.json"`, so proposals that were
already applied are not reported as conflicts. Without Python 3.9+ use the manual checks in
`.agent-memory-kit/curation.md`, and when reopening compare only the `deferred` proposals with the store. Stop on conflicts and preserve the original pass.
Confirm the evidence actually supports the proposed action. Recheck targets
immediately before each edit, including after any earlier archive or index change.
If a previous action already resolved an item, identify it and defer it.

Before the first accepted edit, commit the current text of every file this pass
could change. Otherwise a revert cannot restore a note that was never committed,
and `git mv` refuses to archive it. Set the Bash array `at_risk` to the targets
of all non-flag proposals you will walk, `MEMORY.md`, `ARCHIVE.md` and any note whose links an
archive would rewrite. Tell the user if this makes a commit, and use the new HEAD
as the starting state.

```bash
pending=()
for f in "${at_risk[@]}"; do
  if [ -n "$(git --literal-pathspecs -C "$MEMORY_DIR" status --porcelain --untracked-files=all -- "$f")" ]; then pending+=("$f"); fi
done
if [ "${#pending[@]}" -gt 0 ]; then
  git --literal-pathspecs -C "$MEMORY_DIR" add -- "${pending[@]}" &&
  git --literal-pathspecs -C "$MEMORY_DIR" commit --only -m "before dream-apply($TS): keep original notes" -- "${pending[@]}"
fi
```

Stop if that commit fails.

## 3. Show the report header

Print the header + counts only — don't dump the whole report.

## 4. Walk each proposal

For each:

a. Print id, action, target, confidence, reasoning, evidence, and the `current` → `proposed` excerpts.

b. Ask via `AskUserQuestion`: **Accept / Reject / Edit then accept / Skip rest**.
   - `high` confidence → order Accept-first.
   - `medium` → order Reject-first (forces a read).
   - `low` → order Reject-first and explain the uncertainty.
   - For action `flag` at any confidence, offer acknowledgment or deferral only. Record acknowledgment as reviewed. Never edit memory for a flag.

c. On **Accept**:
   - `modify` → Edit `$MEMORY_DIR/{target}`, replacing `current_excerpt` with `proposed_excerpt`.
   - `archive` → all five steps. An archive that stops early leaves the file reading as live:
     1. **Decide from the filesystem first, then the row.** Run all three, before anything else:
        ```sh
        test -f "$MEMORY_DIR/archive/{target}"                    # A: already under archive/
        test -f "$MEMORY_DIR/{target}"                            # B: still live in the root
        { grep -cF "](archive/{target})" "$MEMORY_DIR/ARCHIVE.md" 2>/dev/null || echo 0; } | head -1   # C: tombstone rows
        ```
        | A | B | C | Do |
        |---|---|---|---|
        | hit | — | any | Genuinely retired. **Stop.** |
        | hit | hit | any | Two copies exist. **Stop and surface** — the root copy is live and an archived one already exists, so which survives is a human's call. |
        | — | — | any | Target is gone (deleted or renamed between dream and apply). **Stop and surface.** |
        | — | hit | 0 | Ordinary archive. All five steps. |
        | — | hit | >0 | Crashed earlier run. **Resume:** skip step 2 — appending again is what produces the duplicate rows lint check 9 reports. Keep the earliest row and drop the rest; that date is the true retirement date, so stamp with it instead of today. Do step 3 only if `grep -c '^archived:' "$MEMORY_DIR/{target}"` is 0. Then 4 and 5. |

        **A missing `ARCHIVE.md` means C is 0, not an error.** A store archiving its first memory has no such
        file — bare `grep -cF` there exits 2 with empty output, which is neither a count nor a hit, so the
        `|| echo 0` above is load-bearing. Step 2's append creates the file.

        **The braces and `head -1` are load-bearing too, for the opposite case.** When `ARCHIVE.md` exists but
        holds no matching row, `grep -c` prints `0` *and* exits 1 — so `|| echo 0` fires in addition to grep's
        own output and C becomes two lines, `0\n0`. That is the ordinary-archive path in any store that has
        ever archived anything, so it is the most common branch, not an edge case. Two lines match neither
        the `0` cell nor `>0`: `[ "$C" = "0" ]` is false and falls to Resume, while `[ "$C" -gt 0 ]` throws
        `integer expression expected`. Resume skips step 2, so no row is ever appended, and steps 4-5 still
        `git mv` the file into `archive/` and drop its index line — retiring a memory with no tombstone and
        no index entry, which nothing in the kit can then find. Measured: missing file `0`; exists-no-match
        `0\n0`; exists-two-rows `2`. With the braces, all three yield one line.

        **B is not optional.** Without it, a target that vanished between dream and apply takes the ordinary branch, step 2 appends a tombstone row, and steps 3-4 then fail against a file that is not there — leaving a row with nothing behind it, which is exactly the row-only half-finished state this section exists to prevent. The Safety section anticipates the same dream-to-apply drift for `modify`; `archive` needs its own guard.

        Match rows with `grep -F "](archive/{target})"` and **never** the bare filename: merge tombstones name the surviving file and split tombstones name the children, and those are live.

        > Why location decides and not the stamp: a row-only hit used to mean "already retired, stop," and the resume clause required the file to already carry `^archived:`. That covered a crash between steps 3 and 4 but **not** one between 2 and 3 — precisely the half-finished archive lint check 1 is defined to detect ("listed in `ARCHIVE.md`, still in the memory root, **with no `archived:` stamp**"). So the kit described a defect its own apply step then refused to repair.

     2. Append `| {today} | [{target}](archive/{target}) | {one-line reason} |` to `$MEMORY_DIR/ARCHIVE.md`.
     3. **Stamp it**: add `archived: {today}` as the last line of the file's frontmatter. This is what stops a later session reading it as live.
     4. **Move it.** `git mv` does not create the destination, and the memory dir is its own git repo — so both, from inside it:
        ```sh
        mkdir -p "$MEMORY_DIR/archive"
        git -C "$MEMORY_DIR" mv "{target}" "archive/{target}"
        ```
        Skipping either kills the step at exit 128 *after* the row and stamp are written, creating the half-finished state this exists to prevent.

        Then repoint links, where `{slug}` is `{target}` without `.md`:
        - Inbound, live files **except `MEMORY.md`** (step 5 owns that line): `]({slug}.md)` → `](archive/{slug}.md)`, `[[{slug}]]` → `[{slug}](archive/{slug}.md)`. Grep for the slug.
        - Outbound, inside the moved file: `](x.md)` → `](../x.md)` for live targets; `](archive/x.md)` → `](x.md)` for already-retired ones.
        - Leave unresolved `[[links]]` alone — those are deliberate placeholders.
     5. Drop the index line from `$MEMORY_DIR/MEMORY.md` — unless the reference is a sub-link inside another entry, where it just needs the `archive/` prefix. An archived file cited as evidence for a live rule is a legitimate link.

     Never `rm` an archived file: it stays readable under `archive/` for on-demand recall.
   - `add` → create the new memory file with proposed content, add an index line to `$MEMORY_DIR/MEMORY.md`.
   - `flag` → write nothing (flags only surface).

d. On **Edit then accept**: show the revised diff and recheck the excerpt before applying the confirmed change. This option applies only to content edits and additions.

e. On **Reject**: skip, log as `rejected`.

f. On **Skip rest**: break, log remaining as `deferred`. Tell the user that `/dream-apply {TS}` picks them up later.

## 5. Write `applied.json`

```json
{ "applied_at": "{ISO}", "decisions": [ {"id": "rot-001", "decision": "accepted"} ] }
```

Give every proposal in the pass exactly one decision: `accepted`, `edited`, `rejected`, `reviewed` (an acknowledged flag) or `deferred`. Write them exactly like that, because the checker rejects any other word. When reopening, change only the decisions you just reviewed, keep the rest as they were and set `applied_at` to now. The earlier version stays in Git history.

## 6. Commit to memory git

If the index changed, run `sh .agent-memory-kit/check-memory.sh "$MEMORY_DIR"` from the context root and report any cutoff. Recheck HEAD and changed paths against the starting state. Stop on conflicting edits. Set the Bash array `paths` to the reviewed memory-relative paths, including both sides of every move, each accepted link edit and `.dreams/$TS/applied.json`. Verify the diff before committing. Create a second array `to_stage` from `paths` excluding already staged removals from `git mv`. Include the receipt in both arrays. Report success only if the commit succeeds.

```bash
git --literal-pathspecs -C "$MEMORY_DIR" add -- "${to_stage[@]}" &&
git --literal-pathspecs -C "$MEMORY_DIR" commit --only -m "dream-apply($TS): N accepted / M rejected / K deferred" -- "${paths[@]}" &&
git -C "$MEMORY_DIR" rev-parse HEAD
```

Commit `applied.json` even if nothing was accepted, so the audit trail is complete. In the message, count only the decisions made in this session.

## 7. Final summary

```
Dream apply complete: {TS}
Accepted: N   Rejected: M   Edited: K   Deferred: L
Memory git HEAD: {short-sha}   Files changed: {count}

To revert this pass after review, use git -C "{MEMORY_DIR}" revert {recorded-commit-sha}
```

## Safety

- Never push memory git anywhere. If a remote exists, refuse and ask the user to remove it.
- Never accept a proposal with empty `evidence`. Reject + warn that the curator broke the schema.
- If a `modify`'s `current_excerpt` no longer matches the file (memory changed between dream and apply), the Edit will error. Surface the conflict; ask the user to resolve manually.
- Don't auto-apply anything. Every proposal goes through review.
