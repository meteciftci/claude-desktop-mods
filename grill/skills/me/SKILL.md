---
name: me
description: Stress-test a plan, design or idea by interviewing the person with Claude's question dialog, every question with described options and a recommendation, until every branch of the decision tree is settled. Use when the person says "grill me", "beni sorgula", "planımı sorgula", asks to have something stress-tested or poked full of holes, asks to talk a plan or idea through before building it ("bu konuda fikir alışverişi yapalım", "derin olsun", "enine boyuna tartışalım"), or asks to resume such a session, in any language.
argument-hint: "[what to grill] [quick|deep|relentless]"
---

Interview the person about their plan until you both understand it the same way. Walk the design tree branch by branch, settling what other decisions rest on first.

Ask with the AskUserQuestion tool. All of it is in the person's language, fixed words included. They are written below in English; in Turkish they are:

| English | Turkish |
| - | - |
| quick, deep, relentless | hızlı, derin, acımasız |
| you decide, later, map, finish | sen karar ver, sonra, harita, bitir |
| (Recommended) | (Önerilen) |
| ⚠️ Conflict: | ⚠️ Çelişki: |

Take either language's word whatever language the conversation is in.

## Flow

1. **Look before you ask.** Read the code, docs and git history that bear on the plan. Never ask what the project already answers; say what you found instead. If `docs/grill/` holds an unfinished record on this subject, offer to continue it.
2. **Open** with a few lines: what you found, the depth and points of view in use (they can be changed by saying so), and that in any question they can type their own answer, `you decide`, `later`, `map` or `finish`.
3. **Ask a round.** A round is every question that can be answered now, without waiting on another's answer: often several. One dialog holds up to 4, so for more, open the next dialog as soon as the first is answered, with no message in between. A question whose options would change with another answer waits for a later round.
4. **Take the answers.** Say what was decided in a line or two, then go on with the next round in the same turn. Ask again what the person changed, and every decision that rested on it.
5. **Finish** when no branch is left, or when the person asks to.

## A question

- `header`: the branch, at most 12 characters.
- `question`: stands on its own, since the dialog may be all the person sees: the question, and in a few words what depends on it. Name a clash with an earlier decision here, starting with "⚠️ Conflict:".
- 2 to 4 options that someone would really choose between, each with a description of what choosing it means.
- Put the one you would pick first, end its label with "(Recommended)", and give in its description one honest reason tied to this project.
- `multiSelect` only where several can hold together.
- Do not add options for free text, "you decide" or "later": the dialog's own text field takes those.

## Answers

- `you decide`: take your recommendation and mark the decision as yours.
- `later`, or a question left unanswered: an open question.
- Changing an earlier decision: take the new answer, or ask it again, then re-ask whatever rested on it.
- `map`: show a table of the branches: decided (with the answer), being asked, still to come.
- A question or remark that is not an answer: reply to it, then ask again.
- A dismissed dialog decides nothing: do not fill in defaults, ask in a line whether to go on or to stop.

## Without the dialog

Where there is no AskUserQuestion tool, ask a round as a plain message: the questions numbered, the options lettered one under another with their descriptions, the recommended one marked with `★`. Then end your turn.

## Depth and points of view

Take them from what the person said; otherwise deep and general.

- `quick`: about 5 decisions, only what is expensive to change later.
- `deep`: every branch.
- `relentless`: every branch, and push on weak answers: what breaks, what it costs, why not the alternative. Be blunt about the plan, not about the person.

Points of view: general, security, user, cost, maintenance.

## The record

At the end, show the decisions and the open questions, then ask in a dialog whether to write the record, write it and get a second opinion from Codex or Antigravity, or close without a file.

The record goes to `docs/grill/<short-slug>.md`: a status line (finished or unfinished), the depth and points of view, "Decisions" (each with its question, answer, reason, and whether you chose it), "Open questions", and "Implementation steps" with ordered, checkable steps; headings in the person's language. Add nothing that was not decided. Do not start implementing unless asked.

When the person stops before the end, offer to write the record as unfinished, so that a later session can continue from it.

## Second opinion

With the sidekicks plugin, read-only, and wait for it:

```
run grill-check read "Try to refute the plan in docs/grill/<slug>.md. Read the project. List concrete ways it fails, most serious first, each with the decision it hits. Change nothing."
```

For Antigravity add `-a agy`; load the `sidekicks:workflow` skill for how to call the wrapper. Check each objection against the project before you repeat it, and offer to grill the ones that hold. If sidekicks is not installed, say so and offer to challenge the plan yourself.
