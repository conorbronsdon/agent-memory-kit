<div align="center">

# agent-memory-kit

> **Maintenance mode.** This project is stable and receives security fixes. New features aren't planned, but issues and pull requests are still welcome.

[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg?style=flat-square)](LICENSE)
[![Podcast](https://img.shields.io/badge/Podcast-Chain_of_Thought-purple?style=flat-square)](https://chainofthought.show/?utm_source=github&utm_medium=referral&utm_campaign=repo-readme&utm_content=agent-memory-kit)
[![X](https://img.shields.io/badge/X-@ConorBronsdon-black?style=flat-square&logo=x)](https://x.com/ConorBronsdon)

</div>

---

![A /dream lint pass in Claude Code: structural checks over the memory store, then evidence-cited proposals — synthetic fixture data from examples/lint-pass](docs/demo.gif)

I gave my coding agent a memory. Two weeks later it was lying to me. Not corrupted, not lost: confidently wrong. A vendor approval it still called "pending" a week after it cleared. Two workflow rules that contradicted each other, both loaded into every session.

Everyone is building agent memory. Almost nobody is building the part that keeps it true. A memory store with no curator does not fade gracefully. It rots, and a confidently-stated stale fact is worse than no memory at all.

This is the curation loop, on its own — the memory-hygiene leg of trust infrastructure for agents. Plain markdown and JSON. No vector store, no database, no SaaS. Five slash commands you can drop into Claude Code (or any agent that runs a prompt as a procedure) in two minutes.

| Beat | Command | Job |
|---|---|---|
| Capture | `/end` | At session close, propose 0 to 2 durable memories |
| Recall | `/start` | At session open, load context plus the memory index and brief yourself |
| Curate | `/dream` then `/dream-apply` | A read-only curator finds rot and contradictions and proposes evidence-cited diffs you review |

`/end` and `/start` run every session. `/dream` runs weekly-ish. `/update` is a lightweight mid-session checkpoint.

Two curators ship today: `rot` (does each memory still match the world?) and `lint` (is the store itself well-formed: index in sync, no duplicates, no contradictions, no dead references?). Run them as `/dream rot` and `/dream lint`.

Capture has a demo moment. Curation does not. It just quietly stops your agent from being confidently wrong next week. That is the whole bet.

**[See it work](examples/)** below, or jump to the **[2-minute quickstart](#quickstart)**.

## See it work

`examples/` ships a synthetic before/after so you can see the payoff before you run anything.

The setup: a populated `memory/` with a project note that says the vendor migration is still "pending approval," plus a `state/blockers.md` that records it closed on 2026-05-12. The note rotted. Capture put it there; nothing checked it since.

Without curation, the agent answers from the rotted note:

> **You:** where does the vendor migration stand?
> **Agent:** It is still pending approval. *(memory said so; it actually cleared on the 12th)*

The `/dream` pass catches it. From the worked artifact in [`examples/dream-pass/`](examples/dream-pass/):

> `project_vendor_migration.md`: memory says "pending approval," but `state/blockers.md` shows "Closed 2026-05-12" and `state/decisions.md` logs the cutover decision the same day. Proposed: rewrite the status to approved, cutover in progress. Evidence cited. You accept. Next session the agent answers correctly.

Walk the whole thing in [`examples/README.md`](examples/README.md).

## How this relates to claude-context-os

This kit is the memory curation loop from [claude-context-os](https://github.com/conorbronsdon/claude-context-os), pulled out to its thinnest adoptable form. One idea: capture, recall, curate, and curate is the part nobody ships. Five commands, markdown in, evidence-cited JSON diffs out. Steal it into whatever setup you already run. claude-context-os is the full context operating system this loop lives inside as one module: identity files, projects, skills, hooks, MCP, the works. If you want the standalone curation pass, you are in the right place. If you want the whole system, go there.

## How this differs

- **vs `CLAUDE.md` alone:** `CLAUDE.md` is static instructions you maintain by hand. This adds a loop that writes memory at session close and audits it for rot on a schedule.
- **vs Claude Code's built-in memory:** built-in memory solves capture and recall. This adds the curation pass that keeps it true, plus git on the memory dir so any pass is one `git revert` away.
- **vs memorizz-style libraries:** memorizz is a database-backed typed memory layer for retention and retrieval. This is the forgetting pass that sits on top of any store: model-driven, human-reviewed. More in [`docs/lessons-from-memorizz.md`](docs/lessons-from-memorizz.md).
- **vs [tendmemory](https://github.com/conorbronsdon/tendmemory):** also mine. This kit is markdown plus slash commands, and it looks for stale notes when you run a pass. tendmemory is a command-line tool that saves where each memory came from and rereads that source when the agent asks. It works today as a pre-release alpha and does more. Start here if you want something small.

## Why file-based

- **Portable.** It's markdown. It survives the framework, the vendor, and this machine.
- **Diffable.** The memory directory is its own git repo. "What changed in this curator pass" is one `git diff`. A bad apply is one `git revert`.
- **Inspectable.** You can read your agent's entire memory in a text editor. No opaque embeddings.

Trade-off: no automatic relevance-decay daemon. So the forgetting has to be a deliberate pass, which is exactly what `/dream` is.

## Install (Claude Code)

You need `git` with a commit identity set, because `init.sh` makes a seed commit in the memory repo. On a fresh machine, set one first:

```bash
git config --global user.name "Your Name"
git config --global user.email "you@example.com"
```

From zero, clone the kit and point `init.sh` at where your context should live:

```bash
git clone https://github.com/conorbronsdon/agent-memory-kit.git
cd agent-memory-kit
./init.sh --path ~/my-context
```

`init.sh` scaffolds the context tree, installs the five commands, copies the curator prompt, and git-inits the memory dir (the load-bearing step you don't want to forget). It is idempotent: re-run it anytime and existing files are left alone. To get a newer version of the kit, see [Upgrade](#upgrade). It has flags for global command install and an external memory dir, see `./init.sh --help`.

Here is what a fresh run prints, so you can see the result before committing to it:

```
agent-memory-kit: scaffolding into /home/you/my-context
  wrote: CONTEXT.md
  wrote: state/current.md
  wrote: .claude/commands/start.md
  wrote: .claude/commands/end.md
  wrote: .claude/commands/update.md
  wrote: .claude/commands/dream.md
  wrote: .claude/commands/dream-apply.md
  commands installed to: /home/you/my-context/.claude/commands
  wrote: prompts/rot.md
  wrote: prompts/lint.md
  wrote: .agent-memory-kit/memory-format.md
  wrote: .agent-memory-kit/curation.md
  wrote: .agent-memory-kit/check-memory.sh
  wrote: .agent-memory-kit/check-proposals.py
  wrote: memory/MEMORY.md
  wrote: memory/ARCHIVE.md
  wrote: memory/archive/.gitkeep
  wrote: .gitignore (ignores /memory/)
  memory git: initialized + seeded (local-only, no remote)
  wrote: memory/.git/hooks/pre-push

Done. Next:
  1. Fill in CONTEXT.md (who you are + routing) and state/current.md.
  2. If memory lives outside this repo, export AGENT_MEMORY_DIR='/home/you/my-context/memory'
  3. Open your agent here and run /start. Close with /end. Curate with /dream.

Try it now: run /dream against the seeded memory to see an empty-but-valid pass.

Memory dir: /home/you/my-context/memory  (keep it local if it holds anything private)
```

If the seed commit fails (for example, no git identity), `init.sh` exits with `seed commit failed` and leaves the memory repo initialized with its files staged. A re-run then stops with `memory git repository exists but has no seed commit`. Set your identity, make the commit yourself, then re-run to finish:

```bash
(cd ~/my-context/memory && git commit -m "seed memory")
./init.sh --path ~/my-context
```

**Windows:** run `init.sh` from Git Bash or WSL. The manual steps below work in any shell, including PowerShell and `cmd`.

### Upgrade

Update your clone of the kit, then point `--upgrade` at your context:

```bash
cd agent-memory-kit
git pull
./init.sh --upgrade --path ~/my-context
```

This replaces only the kit's own files: the five commands, `prompts/` and `.agent-memory-kit/`. It never touches `CONTEXT.md`, `state/`, `sessions/`, your memory notes or the index. It works on installs from any earlier version, including global commands, and is safe to run twice.

If you edited one of the kit's files, your version is kept and listed as `KEPT`, with a `diff` command to compare it with the new one.

**Don't use `--force` to upgrade.** It overwrites `CONTEXT.md`, `state/current.md`, `MEMORY.md` and `ARCHIVE.md` with blank starters, along with any edits you made to the kit's files.

### Manual install

If you'd rather wire it yourself:

1. Copy `commands/*.md` into your project's `.claude/commands/` (or `~/.claude/commands/` for global).
2. Copy `prompts/*.md` (the curator prompts) into the project root's `prompts/` (where `/dream` reads them).
3. Scaffold your context from `context-starter/` (see [Quickstart](#quickstart)).
4. Copy `docs/memory-format.md`, `docs/curation.md`, `check-memory.sh` and `check-proposals.py` into `.agent-memory-kit/` in the context root.
5. Point the kit at a memory directory (see [Memory directory resolution](#memory-directory-resolution)).
6. If `memory/` is inside the context, add `/memory/` to the context's `.gitignore`, even if the context isn't a Git repo yet. Otherwise `git add -A` records `memory/` as an embedded repository.

Portable beyond Claude Code: the commands are plain markdown instruction files. Any agent runner that can execute a prompt-as-procedure can run them.

## Check a proposed edit before review

With Python 3.9+ you can check the fictional lint pass from the kit root.

```bash
python3 check-proposals.py examples/lint-pass/proposals.json --memory-dir examples/lint-pass/memory
```

This checks 15 proposals against their original files, including a deletion,
a resumed archive and flags that make no edits. Omit `--memory-dir` to check
structure alone. The [review guide](docs/curation.md#checking-a-pass) covers
limitations. The helper runs offline, prints no excerpts and writes nothing.
Installation and manual review still work without Python.

## Quickstart

```
your-context-repo/
├── CONTEXT.md              # who you are + routing rules (your agent reads this first)
├── state/
│   └── current.md          # active priorities + open threads (the "where am I" file)
├── sessions/
│   └── YYYY-MM-DD.md        # append-only episodic log, written by /end
└── memory/                 # durable, cross-session facts (its own git repo)
    ├── MEMORY.md           # the index, loaded every session (target 100 lines)
    ├── ARCHIVE.md          # tombstone rows for retired memories
    ├── {topic}.md          # live detail files, loaded on demand
    └── archive/            # retired files, stamped `archived: YYYY-MM-DD`
```

`init.sh` builds this for you. To do it by hand: copy the `context-starter/` tree, fill in `CONTEXT.md` and `state/current.md`, then `git init` inside `memory/`:

```bash
cd memory && git init && git add -A && git commit -m "seed memory"
```

The tree above shows `ARCHIVE.md` and `archive/`, but `context-starter/` does not include them. `/dream-apply` creates `archive/` and appends the first row to `ARCHIVE.md` the first time it retires a memory, so neither is needed up front.

## Check the memory index

From the installed context root, run `sh .agent-memory-kit/check-memory.sh`.
Optionally pass a memory directory as the first argument to override discovery.
The checker prints counts and the first affected line without printing private
text. It returns 0 within the automatic load limits, 1 for a possible cutoff
and 2 for a missing index or invalid invocation.

The kit recommends 100 lines. The Claude Code auto-memory estimate uses
200 lines or 25,000 on-disk bytes, whichever binds first. This conservative
estimate counts both bytes of a CRLF newline. Other runners may read the
whole file explicitly.

## Memory directory resolution

The session and dream commands resolve the memory dir with `check-memory.sh --print-dir`, in this order:

1. `$AGENT_MEMORY_DIR` if set
2. `./memory/` if it exists in the repo
3. Claude Code's own store for the project: `~/.claude/projects/<project>/memory/`, or under `$CLAUDE_CONFIG_DIR` when that is set

Claude Code keeps one store per Git repository, so subdirectories and linked worktrees use the main checkout's store. Outside Git it uses the current directory. `<project>` is that absolute path with every character other than an ASCII letter or digit replaced by `-`. A character outside the Basic Multilingual Plane, such as most emoji, becomes `--`.

Set `$AGENT_MEMORY_DIR` yourself if you moved the store with Claude Code's `autoMemoryDirectory` setting, or renamed it with `CLAUDE_CODE_PROJECT_DIR_NAME` (the kit reads neither), or if the encoded path is longer than 200 characters.

`/end` commits the notes it saves to the memory repo. `/dream-apply` commits any still-uncommitted note before editing it, so a revert brings back the original text.

When `memory/` sits inside your context, `init.sh` adds it to the context's `.gitignore`, so a context repo doesn't record it as an embedded repository. `--upgrade` doesn't edit `.gitignore`. On an older install, run `init.sh` again without `--upgrade`, with the same options you first used: it leaves existing files alone and adds the line. If your context repo already tracks `memory/`, it prints a command to untrack it instead. Run that, then run `init.sh` once more.

Keep the memory repo **local-only** if it holds anything private. No remote. The dream commands are told never to push, and `init.sh` installs a `pre-push` hook that blocks pushes from the memory repo (bypassable with `--no-verify`).

## Docs

- [`docs/philosophy.md`](docs/philosophy.md): capture vs. curate vs. recall, and why curation is the missing one.
- [`docs/memory-format.md`](docs/memory-format.md): the file format, frontmatter, the four memory types, links, the index/detail split, the budget cap.
- [`docs/curation.md`](docs/curation.md): the curator architecture, inputs, evidence-gated proposals, human-reviewed apply, git-on-memory.
- [Lessons from Anthropic's dreaming research](docs/lessons-from-anthropic-dreaming.md) reviews cadence, evidence, capture tags and who can correct a note.
- [`docs/lessons-from-memorizz.md`](docs/lessons-from-memorizz.md): what this kit adopts from Richmond Alake's `memorizz`, and where it diverges.

## Lineage

The capture/recall framing owes to the public conversation on agent memory (memory-as-first-class-primitive; "don't delete, forget" / decay scoring). The curator-pass idea echoes NousResearch's Hermes "curator" passes and Anthropic's "dreaming" preview. This kit's contribution is the smallest substrate that runs the curator pass today: markdown in, evidence-cited JSON diffs out, human in the loop, git underneath.

## About

Built by [Conor Bronsdon](https://conorbronsdon.com/?utm_source=github&utm_medium=referral&utm_campaign=repo-readme&utm_content=agent-memory-kit). I host the [Chain of Thought](https://chainofthought.show/?utm_source=github&utm_medium=referral&utm_campaign=repo-readme&utm_content=agent-memory-kit) podcast on AI infrastructure and developer tools; this kit came out of running agent memory in production across my own repos and watching it rot. More tools like this: [ai-tools-for-creators](https://github.com/conorbronsdon/ai-tools-for-creators) and [claude-code-skills](https://github.com/conorbronsdon/claude-code-skills). Find me on [X](https://x.com/ConorBronsdon).

---

## Disclaimer

*This is an independent personal project, not affiliated with, sponsored by, or endorsed by any company. All views expressed are my own.*

## More from me

- [avoid-ai-writing](https://github.com/conorbronsdon/avoid-ai-writing?utm_source=github&utm_medium=referral&utm_campaign=repo-readme&utm_content=agent-memory-kit): a skill that audits and rewrites text to remove AI writing patterns.
- [What I'm building](https://conorbronsdon.com/builds/?utm_source=github&utm_medium=referral&utm_campaign=repo-readme&utm_content=agent-memory-kit): agent skills, MCP servers and creator tools.

## License

MIT (see [`LICENSE`](LICENSE)).
