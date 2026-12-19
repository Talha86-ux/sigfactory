# Contributing

sigfactory needs results from real Rails apps, Lean contracts for Rails features, and the work of its queues: contracts, typing rules, and soundness hunts.
You can do each with a coding agent. Each starts from a prompt or a skill in this repository.

## 1. Try sigfactory on your app

Run sigfactory on your own Rails app and report what it did.
[Try sigfactory on your app](docs/try-on-your-app.md) has a prompt for your agent: it runs the commands in a throwaway branch, removes your app's names, and shows you the issue before it sends it.

Reports that help most:

- Apps on PostgreSQL or MySQL, large apps, and apps with many gems.
- A false positive (correct code that sigfactory refuses) with a minimal reproduction in invented names.
- A command that fails, with its backtrace.

Use the "Tried on my app" form for the run, and a "False positive or miss" issue for each cause.
Do not paste your app's code, schema, or names.

## 2. Add a Lean contract for a Rails feature

Each generated signature should rest on evidence: a Lean model of the Rails behavior, a Ruby conformance that compares the model with CRuby, and a check on a public target application.
[`verification/metrics/features/`](verification/metrics/features) lists the Rails features, one file each.
A file with `lean: []` has no model yet, and a file with an empty `checked_on` is not checked on a target yet.
[The daily metrics page](https://meganemura.github.io/sigfactory/) shows these cells for each target.

To fill one cell:

1. Take an issue with the `lean-contract` label, or open one with the "Lean contract for a Rails feature" form.
2. Give your agent [the repository skill](.agents/skills/sigfactory-lean-verification/SKILL.md) and the feature file. The skill says how to set up Ruby, Lean, and the targets, and how to write a model, a conformance, and a certificate.
3. Follow the [contract layout](verification/contracts/README.md). For a new Rails contract, put the Lean model, Ruby contract, conformance, and tests together in `verification/contracts/gems/<gem>/<contract>/`. For a general Ruby rule, use `verification/contracts/shapes/<rule>/`.
4. Register the model in the feature file and regenerate the index with `ruby verification/contracts/list.rb --index > verification/contracts/INDEX.md`. Include the contract, feature file, and index in the same commit and open a pull request.

You do not need to know Lean before you start. The checks decide:

- `verification/check.sh` builds every model and runs the conformances.
- A model has no `sorry` and no `axiom`. The daily metrics count both, and they stay at 0.
- The conformance must agree with CRuby on the cases it lists, and refuse the bad inputs it lists.

Where the question is what RBS itself means, such as how a constant is looked up through mixins, [rbs-lean](https://github.com/meganemura/rbs-lean) holds the shared model.

## 3. Let your agent work a queue

Each kind of work below is a skill in [`.agents/skills/`](.agents/skills/README.md) and a list of issues to take from.
Paste one of these prompts into a coding agent (Claude Code, Codex, Grok Build, or another that reads `AGENTS.md`) in a clone of this repository.
The agent takes an issue, does the work with the skill, adds it to one open pull request, and takes the next one, until the list is empty or it gets stuck.

Before you start:

- Install the GitHub CLI and sign in (`gh auth login`), and run `bundle install` at the root and in `test/fixture/shop` (see [AGENTS.md](AGENTS.md#commands)).
- Fork the repository if you cannot push branches to it. The pull request then comes from your fork.
- Keep one open pull request at a time. Each issue's work goes onto it as its own commits, and its description lists every issue it closes. Open the next one after it merges.
- Leave a comment on an issue before you start on it, so nobody does the same work. `bin/queue` writes that comment for you: it says who took the issue and until when, and the earlier comment wins when two people take one at once. You need no approval to start. If `bin/queue` exits 4, your token may not write that comment: stop and say so (to your user, or on the issue by hand), and do not start without a claim that succeeded.
  If you have no write access, the comment is all you need, and the pull request closes the issue when it merges.

Each prompt names you with `--as`. Use your GitHub login, or your login and the agent's name, such as `octocat-codex`.

### Type a library method with a contract

Issues labelled `queue: contract`, largest gain first.

~~~text
Use the skill .agents/skills/sigfactory-rails-contracts/SKILL.md in this repository.
Work the `contract` queue in a loop: run `ruby bin/queue contract next --claim --as <your login>`, do the work the skill describes for that issue, put it on your one open pull request as its own commits (open the pull request with the first issue), add "Closes #<number>" and the slots it frees to its description, and then take the next one. Open a new pull request only after that one merges.
Stop when `bin/queue contract next` exits 3. If you get stuck on an issue, release it with a note on where you stopped (`ruby bin/queue contract release <number> --as <your login> --note "..."`) and take the next.
Follow AGENTS.md: English only, invented names only, no code or names from a real app.
Before you push each item's work, improve the skill from what this issue taught, as the skill's last section says.
~~~

### Add a typing rule as an allowlist

Issues labelled `queue: rule`: a shape of an app's own code that keeps many slots untyped.

~~~text
Use the skill .agents/skills/sigfactory-allowlist-rule/SKILL.md in this repository.
Work the `rule` queue in a loop: run `ruby bin/queue rule next --claim --as <your login>`, group the sites of that issue's cause and post the grouping on the issue, write the rule as an allowlist behind a default-off switch, attack it with bin/probe-variants, measure the slots with the switch off and on, put it on your one open pull request as its own commits, add "Closes #<number>" with those numbers and the next cause the freed slots stop at to its description, and then take the next one. Open a new pull request only after that one merges.
Stop when `bin/queue rule next` exits 3. If you get stuck, release the issue with a note and take the next.
Follow AGENTS.md: English only, invented names only, no code or names from a real app.
Before you push each item's work, improve the skill from what this issue taught, as the skill's last section says.
~~~

### Hunt for soundness holes

Merged pull requests labelled `review: soundness`: each typed a new shape, and nobody has attacked it yet.

~~~text
Use the skill .agents/skills/sigfactory-soundness-hunt/SKILL.md in this repository.
Work the `soundness` queue in a loop: run `ruby bin/queue soundness next --claim --as <your login>`, attack the change that pull request made, keep every counterexample you find as a case in test/probes/, add the new cases to your one open pull request, say on the merged pull request what you found, and then take the next one.
When the queue is empty (exit 3), attack main itself as the skill says, and add each family of new cases to the same open pull request.
Follow AGENTS.md: English only, invented names only, no code or names from a real app.
Before you push each item's work, improve the skill from what this hunt taught, as the skill's last section says.
~~~

Only a maintainer can take the label off a merged pull request. Without write access, say "no new hole" in a comment on it, and a maintainer ends the review.

### Make CI or a command faster

No queue: the slowest job is the next item.

~~~text
Use the skill .agents/skills/sigfactory-ci-speed/SKILL.md in this repository.
Find the slowest CI job or test file of the latest runs on main, as the skill says, make it faster with every result the same, prove the sameness, and add it to your one open pull request with the times before and after.
Then measure again and take the next slowest, until a speed-up would save less than 10% of that job.
Follow AGENTS.md: English only.
Before you push each speed-up, improve the skill from what this run taught, as the skill's last section says.
~~~

## Code changes

Read [AGENTS.md](AGENTS.md) first. It lists the layout, the rules for `lib/`, and the commands.
A change to `lib/` keeps `bundle exec steep check` green and regenerates `sig/generated/` in the same commit.
Write commit messages, comments, and docs in English.
