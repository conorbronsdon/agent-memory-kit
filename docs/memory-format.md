# Memory file format

One fact per file. A small index loads every session; detail files load on demand.

## Layout

```
memory/
├── MEMORY.md          # index — one line per memory, loaded EVERY session. Target 100 lines.
├── ARCHIVE.md         # tombstone rows, one per retired memory
├── {slug}.md          # one LIVE detail file per fact, loaded on demand
└── archive/
    └── {slug}.md      # retired files, each stamped `archived: YYYY-MM-DD`
```

`MEMORY.md` is the only file loaded into every conversation, so the kit targets 100 lines for easy scanning. Claude Code auto memory loads the first 200 lines or 25,000 bytes, whichever comes first. The checker uses the decimal interpretation of 25 KB and counts on-disk bytes including CRLF. Explicit reads by other agents may have different limits. Run `sh .agent-memory-kit/check-memory.sh` in the installed context. If a cutoff is likely, shorten the index or propose consolidation before archiving anything. Detail files are exempt — they're pulled only when relevant.

The `MEMORY.md` index holds **one line per memory**, never memory content:

```markdown
- [Short Title](slug.md) — one-line hook used to decide relevance during recall
```

## Detail file

Each detail file is a single fact with frontmatter:

```markdown
---
name: <short-kebab-case-slug>
description: <one-line summary — used to decide relevance during recall>
metadata:
  type: user | feedback | project | reference
---

<the fact. For feedback/project, follow with **Why:** and **How to apply:** lines.
Link related memories with [[their-slug]].>
```

## The four types

| Type | What it holds | Rots? |
|---|---|---|
| `user` | Who the user is — role, expertise, durable preferences | rarely |
| `feedback` | Guidance on *how the agent should work* — corrections and confirmed approaches. Always include the **why**. | almost never |
| `project` | Ongoing work, goals, constraints not derivable from the code or git history. Convert relative dates to absolute. | **fast** |
| `reference` | Pointers to external resources — URLs, dashboards, tickets, IDs | slowly |

The type drives curation. `project` memories make claims about in-progress work ("submitted, awaiting approval") that flip from true to false as the work moves — the curator audits these hardest. `feedback`/`user` memories almost never rot — the curator skips them unless they cite a specific dated incident that's been superseded.

## Links

In a detail file's body, link related memories with `[[slug]]`. Link liberally. A `[[slug]]` that doesn't resolve yet is fine — it marks a memory worth writing later, not an error. Links are how the curator finds clusters worth consolidating.

## Writing rules

- **One fact per file.** If you're tempted to use "and," it's two memories.
- **Absolute dates, never relative.** "by 2026-06-10," not "by next Tuesday." Relative dates are rot waiting to happen.
- **Check for an existing file first.** Update the file that already covers it rather than creating a duplicate.
- **Don't save what the repo already records.** Code structure, past fixes, git history, and anything already in `CONTEXT.md` are not memories.
`archived: YYYY-MM-DD` appears in the frontmatter of retired files only — written when the file moves to `archive/`, and the reason a later session can tell it is not live.

- **Delete memories that turn out wrong.** A wrong memory is a liability, not history. (History goes to `ARCHIVE.md` only when the entry was *once* true.)

## The friction-point heuristic (when to capture)

At session close, before proposing a memory, ask: *was there a friction point this session that a memory entry would have prevented?* A tool you had to re-learn. An error you've hit before. A convention you had to re-infer. If yes, that's the memory. Repeating a mistake the system could have prevented is a system failure — turn it into a durable rule.
