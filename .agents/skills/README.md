# Skills of this repository

Each folder here holds one skill: a procedure that an agent runs from start to end, written as a `SKILL.md` file with `name` and `description` in its front matter.

| Skill | Use it to |
|---|---|
| [sigfactory-lean-verification](sigfactory-lean-verification/SKILL.md) | infer a Ruby or Rails contract, write a Lean model, measure generated RBS |
| [sigfactory-ci-speed](sigfactory-ci-speed/SKILL.md) | make CI, the test suite, or `sigfactory rbs` faster with the same results |
| [sigfactory-rails-contracts](sigfactory-rails-contracts/SKILL.md) | type a method of Rails or another gem with a contract, from its source to the slots it frees |
| [sigfactory-allowlist-rule](sigfactory-allowlist-rule/SKILL.md) | type a shape of the app's own code with a rule that lists what it proves, behind a switch, and show the slots it frees |
| [sigfactory-soundness-hunt](sigfactory-soundness-hunt/SKILL.md) | find run-time values that a type sigfactory writes does not hold, and keep each as a case in `test/probes/` |
| [sigfactory-runtime-review](sigfactory-runtime-review/SKILL.md) | check with sigtap that the types a merged change writes for a Rails app hold while its suite runs |

## Why here, and in this form

- `.agents/skills/` is the folder that several coding agents read for the skills of a repository: Codex reads it, and Grok Build reads it beside `.grok/skills/` and `.claude/skills/`.
  `.claude/skills` is a link to this folder, so Claude Code reads the same files.
  One copy means one text to improve.
- `SKILL.md` with `name` and `description` is the form those agents share.
  An agent that reads no skills at all still finds them from the table in `AGENTS.md`.
- A skill holds a procedure and what earlier runs learned.
  The rules of the repository stay in `AGENTS.md`, and a skill links to them in place of a copy, so the two do not drift.

## Work a queue

A skill whose work comes as items names its queue of `bin/queue`, such as `soundness`, `contract`, or `rule`, and runs in a loop: take the next item, hold it, do the work, end the hold, and take the next one, until the queue is empty. Keep one open pull request at a time: put each item's work on it as its own commits, list every issue it closes in its description (`Closes #N`), and open the next pull request only after it merges. If a command exits 4, the token may not write the claim comment or open the issue: stop and tell your user what it printed. Never work on an item without a claim that succeeded. The hold keeps two agents off one item, and an item given back with a note lets the next agent go on from there.

## Keep a skill current

A skill is a record that each run improves.
When you finish a task with a skill, and before you hand the work on, read the skill again against what happened:

1. A step that was wrong, missing, or out of date: change it.
2. A command, a flag, a path, or a number that changed: correct it from the run you made.
3. A trap that cost you time, and that a next run would hit too: add it under the skill's traps, with the way out.
4. A step that never helped: remove it.

Put the change in the same pull request as the work, or in a pull request of its own when the work had none.
Write it as the rest of the repository is written: in English, with invented code only, and without names of real apps, private tools, or internal working notes.
Keep each skill short enough to read before the work starts. When a part grows into a procedure of its own, move it into a new skill and add a row to the table above and to `AGENTS.md`.
