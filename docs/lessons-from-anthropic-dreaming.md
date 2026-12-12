# What dreaming can teach a memory curator

A project note says “The export now runs nightly.” A session log shows someone
*proposed* the change. The latest decision says the team postponed it. A useful
curator can distinguish an inaccurate note from a plan that later changed.
Either way, the reviewer needs the record that settles the question.

Lance Martin's [The components of agent memory](https://www.anthropic.com/research/components-of-agent-memory)
describes how Anthropic uses idle time to revisit transcripts, correct notes,
build linked summaries and decide what to load next time. Its example in
Figures 6–8 shows a mistaken location surviving into later sessions until the
agent checks an earlier transcript. The discussion of compute costs leaves
the best review cadence open.

## Where the kit stands

[`rot`](../prompts/rot.md) compares project and reference notes with decisions,
blockers, current state, dated session logs and commits. [`lint`](../prompts/lint.md)
checks the store itself. The [curator catalog](curation.md) describes a future
`pattern` pass for friction in at least three sessions. The kit has no general
transcript index or record of which memories influenced a decision.

[`/dream`](../commands/dream.md) can write its local Git review artifact.
Its inputs stay read-only. [`/dream-apply`](../commands/dream-apply.md) asks a
human about each proposed change and records the result. The recommendations
below leave those boundaries in place.

## Four decisions

| Idea | Verdict | Reason and review boundary |
| --- | --- | --- |
| Weight `rot` by access or likely change | **Adapt** | A dated decision changing a dependency is a useful reason to review linked notes first. Filesystem access times can reflect backups or the curator's own reads. Try ordering by changed evidence with periodic full coverage. Ordering grants no write permission. A proposed change still needs a citation and human approval. |
| Tag important moments during capture for `pattern` | **Skip** | A tag records a prediction about future importance and adds work to every session. Three tags on one event could exaggerate recurrence. Keep ordinary session notes. A future read-only pass should cite three distinct sessions before proposing an addition for human review. |
| Search transcripts when evidence is missing | **Adapt** | Search only the explicitly scoped, dated local session notes first. Preserve file, line and date for qualifying evidence. Repetition of the original assertion is circular. Without independent support, leave the memory alone and record the gap in the report. A reviewer decides any supported edit. No automatic expansion into raw or private transcripts. |
| Let a background pass correct mistakes directly | **Keep the kit's review gate** | Anthropic describes an agent rewriting a mistaken note. Here the curator proposes a narrow `modify` with evidence, or an `archive` only for a wholly historical note with two or more sources and a review of inbound links. A cited conflict can be a `flag`. Only the human-approved apply pass changes memory and commits the result. |

In the export example, a dated decision delaying the rollout supports a
correction to the claim that it runs nightly. A log saying “discussed exports”
doesn't. A still-useful note about the export format should survive either way.

## Follow-up issue draft — test change-based review order

**Question.** Can a reviewer find more stale notes within the same reading
budget by starting with notes linked to changed state files?

**Experiment.** Build a disposable Git fixture of 12 invented notes with
dated evidence. Include a new decision reversing a prior plan, an unchanged
but wrong note, a copied assertion across three sessions, a changed note with
no supporting evidence, and an old note still cited by active work. Freeze the
expected decisions before running either order.

1. Compare a full pass in filename order with a pass that queues notes linked
   to changed evidence first. Give each the same first four review slots.
2. Record supported corrections found in the first four, false proposals,
   uncited claims and records read. Finish both passes and compare coverage.
3. Require the same final coverage, zero uncited proposals and no edits to
   inputs. Verify that a rejected proposal leaves the store intact. Re-run
   after a checkout that changes filesystem timestamps.

Keep the simpler order unless the early results improve without missing the
unchanged wrong note. Leave scheduling, access tracking and prompt changes
out of this experiment. No issue or scheduled job is created by this draft.

## Limits

The article reports results on tasks and internal document collections we
cannot reproduce here. Its results do not establish a cadence, accuracy gain
or compute saving for this kit. The export example and proposed fixture are
invented. This review has no live memory data or benchmark results.
