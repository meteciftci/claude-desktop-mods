# grill

[Türkçe](README.tr.md)

Stress-test a plan or design before you build it. Claude interviews you with its own question dialog: options listed one under another, what each means, which one it would pick and why. Related questions that do not depend on each other come together, and each answer goes straight back, with no message to send.

Inspired by [robmitt/grill-me-skill](https://github.com/robmitt/grill-me-skill); written from scratch.

## Install

```
claude plugin marketplace add meteciftci/claude-desktop-mods
claude plugin install grill@desktop-mods
```

Start a new session or run `/reload-plugins`.

## Use

Type `/grill:me <plan>`, or just say it in any language: "grill me about …", "let's talk this idea through, go deep". The command always works; plain words rely on Claude recognising them.

**Depth** goes in the same message: `quick`, `deep` (the default) or `relentless`; in Turkish `hızlı`, `derin`, `acımasız`. For example `/grill:me the new login flow, relentless`. A point of view works the same way: "from a security angle".

In any question you can type your own answer, `you decide`, `later`, `map` or `finish` (`sen karar ver`, `sonra`, `harita`, `bitir`). Questions and labels come in the language you write in.

## What you get

- **Depth** and **points of view** (general, security, user, cost, maintenance).
- **You decide / later / change:** take the recommendation, park a question, or change an earlier decision; the ones resting on it are asked again.
- **Decision map** on request, and a **contradiction warning** when an answer clashes with an earlier one.
- **Decision record:** written to `docs/grill/<slug>.md` with implementation steps. An unfinished one can be continued later.
- **Second opinion:** have Codex or Antigravity try to refute the plan (needs the [sidekicks](../sidekicks/) plugin).

## What it runs and stores

It is a single skill: no code, processes or network of its own. Writing the record file goes through Claude's usual file tools and their permissions.

## Development

```
claude plugin validate grill
```
