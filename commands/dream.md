---
name: dream
description: Run a curator pass over the memory dir. Produces a proposal artifact for /dream-apply. Default curator: rot.
allowed-tools: Read, Bash, Write, Glob, Grep
---

# /dream — memory curator pass

Read-only curator over your memory + recent history. Produces a reviewable proposal artifact. It never edits memory directly — that's `/dream-apply`. Background: `.agent-memory-kit/curation.md`.

## Usage

```
/dream                # default curator: rot
/dream rot            # explicit
/dream lint           # structural integrity: index drift, duplicates, contradictions, dead references
/dream pattern        # if prompts/pattern.md exists
```

## 1. Resolve the curator

If `$ARGUMENTS` is empty or `rot`, use rot. Otherwise check `prompts/{name}.md` exists; if not, list available curators and stop.

## 2. Resolve the memory dir

Resolve `$MEMORY_DIR` once for this session. From the context root run `sh .agent-memory-kit/check-memory.sh --print-dir`. It uses `$AGENT_MEMORY_DIR` when set, then `./memory`, then Claude Code's store for this repository. If it fails, report its message. Never silently switch to a different store.

Confirm the resolved directory is the root of its own local Git checkout before writing. Treat every `memory/` path in curator prompts as relative to this store. Use the guides installed in `.agent-memory-kit/` for references to the kit's docs.

## 3. Timestamp + artifact dir

```bash
TS=$(date -u +%Y-%m-%dT%H-%M-%SZ)
DREAM_DIR="$MEMORY_DIR/.dreams/$TS"
mkdir -p "$MEMORY_DIR/.dreams"
mkdir "$DREAM_DIR"
```

Stop on a directory collision or any creation error. Never replace a previous pass.

## 4. Load the curator prompt

Read `prompts/{curator}.md` in full — it's your role + output schema for the rest of this command.

## 5. Gather inputs (read-only)

Per the curator's required inputs (rot needs all of these; lint needs only the memory dir plus cheap existence checks, per its prompt). `state/`, `sessions/` and the project's `git log` belong to the context root, the directory you started in. They are never inside `$MEMORY_DIR`, so don't `cd` into the store:
- `ls "$MEMORY_DIR"/*.md` and read `MEMORY.md` and each note. Take the type from the frontmatter, because filenames need no prefix. Skip `user` and `feedback` notes unless the curator asks.
- Read the context root's `state/*.md` (decisions, blockers, current — whichever exist).
- For rot, select session logs by filename date, ignoring modification times.
  Use the pass date in UTC and the 13 preceding dates. Read the listed files
  in order. An empty list is valid. Stop if date conversion fails.

  ```bash
  day=${TS%%T*}
  for ((i=13; i>=0; i--)); do
    stamp=$(date -u -d "$day $i days ago" +%F 2>/dev/null ||
            date -u -j -v-"${i}"d -f "%Y-%m-%d" "$day" +%F) || exit 1
    if [ -f "sessions/$stamp.md" ]; then printf '%s\n' "sessions/$stamp.md"; fi
  done
  ```
- `git log --since="14 days ago" --oneline`.

## 6. Write `inputs.json`

Record the UTC window, actual selected paths and line counts, and the Git revisions consulted. Treat the result as an input inventory. Later edits can change the contents at those paths.

## 7. Run the curator

Follow the role + classification logic in the loaded prompt. Walk every target. **Be conservative — empty-evidence proposals get rejected at apply time.**

## 8. Write `proposals.json`

Schema in the curator prompt. Every proposal needs: `id`, `action`, `target`, `reasoning`, `evidence` (array, never empty), `current_excerpt`, `proposed_excerpt`, `confidence`.

Before committing, check the proposed edits against the original files with
`python3 .agent-memory-kit/check-proposals.py "$DREAM_DIR/proposals.json" --memory-dir "$MEMORY_DIR"`.
Without Python 3.9+ perform the manual checks in `.agent-memory-kit/curation.md`.
Resolve invalid items in the new artifact and recheck before writing the report.

## 9. Write `REPORT.md`

Header + counts, then findings grouped by confidence, then skipped items. Footer: `Run /dream-apply {TS} to review and apply.`

## 10. Commit the artifact to memory git

```bash
artifacts=(".dreams/$TS/inputs.json" ".dreams/$TS/proposals.json" ".dreams/$TS/REPORT.md")
git -C "$MEMORY_DIR" add -- "${artifacts[@]}" &&
git -C "$MEMORY_DIR" commit --only -m "dream($TS): {curator} — N proposals" -- "${artifacts[@]}"
```

## 11. Surface the result

```
Dream pass complete: {curator}
Artifact: {MEMORY_DIR}/.dreams/{TS}/REPORT.md
Proposals: N (H high, M medium, L flag)
Top finding: {one-line summary}

Review and apply: /dream-apply {TS}
```

## Guards

- Curator MUST NOT modify any input file. Read-only on `memory/`, `state/`, `sessions/`.
- Curator MUST NOT push the memory git repo anywhere. Local-only by design.
- Curator outputs MUST NOT carry content your memory's scope rules exclude (employer identifiers, internal project names, other repos' state). Session logs may contain residue that earlier filters missed — exclude it from proposals rather than propagating it into memory.
- If `$ARGUMENTS` names a curator that doesn't exist yet, refuse and list what's available.
