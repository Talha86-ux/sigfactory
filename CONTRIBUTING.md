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

Each kind of work below is a skill in [`.agents/skills/`](.agents/skills/README.md) and a list of items to take from.
Each prompt is complete on its own: paste it into a coding agent (Claude Code, Codex, Grok Build, or another), in an empty folder, and it clones the repository (or a fork, when you cannot push to it), installs what it needs, checks your GitHub access, and then takes an item, does the work with the skill, adds it to one open pull request, and takes the next one, until the list is empty or it gets stuck.
You need the GitHub CLI signed in (`gh auth login`) and Ruby 4.0 (3.4 at least). The agent stops and tells you when one of them is missing.

The agent leaves a comment on each item before it starts, through `bin/queue`, so nobody does the same work: it says who took the item and until when, and the earlier comment wins when two take one at once. You need no approval to start.
Without write access, that comment is all a claim needs, and the pull request closes the issue when it merges.
If `bin/queue` exits 4, the token may not write that comment: the agent stops and says so, and does not start without a claim that succeeded.
Each prompt names you with `--as`. Use your GitHub login, or your login and the agent's name, such as `octocat-codex`.

### Type a library method with a contract

Issues labelled `queue: contract`, largest gain first.

~~~text
Work on https://github.com/meganemura/sigfactory, typing methods of Rails and other gems with contracts, with the skill .agents/skills/sigfactory-rails-contracts/SKILL.md.

Set up first, in a new folder, and stop and tell me what is missing if any step fails. Do not work around a failed step.
1. GitHub: run `gh auth status`. Stop if gh is missing or not signed in. Run `gh api repos/meganemura/sigfactory --jq .permissions.push` to see whether I can push to the repository.
   - true: `gh repo clone meganemura/sigfactory && cd sigfactory`.
   - false: `gh repo fork meganemura/sigfactory --clone && cd sigfactory`. Branches go to my fork, and pull requests go from my fork to meganemura/sigfactory.
   My token must be able to comment on issues and open pull requests on meganemura/sigfactory, and push to the repository the branch goes to (a classic token with the `public_repo` or `repo` scope, or a fine-grained token with write access to contents, issues, and pull requests). If `gh auth status` shows a token without that, stop and tell me.
2. Ruby: use Ruby 4.0 (3.4 at least; the committed fixture was written with 4.0, and some tests skip on another Ruby). Stop if `ruby -v` shows less than 3.4.
3. Install: `bundle install` at the root, then in test/fixture/shop run `bundle config set --local frozen true` and `bundle install`.
4. Work from the root of the clone from here on. Read AGENTS.md and the skill named above before anything else.
5. My name in the queue: NAME = my GitHub login (`gh api user --jq .login`) followed by `-` and your agent's name, such as `octocat-codex`.

Then work in a loop:
- Take the next issue: `ruby bin/queue contract next --claim --as NAME`. Exit 3 means the queue is empty: stop and tell me.
- Do the work the skill describes for it, put it on the open pull request, and add `Closes #NUMBER` with the slots it frees to the description.
- End the hold: `ruby bin/queue contract done NUMBER --as NAME --note "PR #N: ..."`. Then take the next issue.

Rules for the whole run:
- Work only on an item you claimed. If `bin/queue ... next --claim` fails for any reason other than exit 3 (the queue is empty), stop and tell me the error; never start an item whose claim did not succeed. Claim again (`claim NUMBER --as NAME`) before the hold of 60 minutes runs out.
- Keep one open pull request at a time: put each item's work on it as its own commits, and list every issue it closes in its description (`Closes #N`). Open a new pull request only after that one merges.
- Follow AGENTS.md: English only, invented names only, no code or names from a real app.
- Before you push each item's work, improve the skill from what the item taught, as the skill's last section says.
- If you get stuck on an item, give it back with a note on where you stopped (`ruby bin/queue QUEUE release NUMBER --as NAME --note "..."`) and take the next.
~~~

### Add a typing rule as an allowlist

Issues labelled `queue: rule`: a shape of an app's own code that keeps many slots untyped.

~~~text
Work on https://github.com/meganemura/sigfactory, adding typing rules as allowlists, with the skill .agents/skills/sigfactory-allowlist-rule/SKILL.md.

Set up first, in a new folder, and stop and tell me what is missing if any step fails. Do not work around a failed step.
1. GitHub: run `gh auth status`. Stop if gh is missing or not signed in. Run `gh api repos/meganemura/sigfactory --jq .permissions.push` to see whether I can push to the repository.
   - true: `gh repo clone meganemura/sigfactory && cd sigfactory`.
   - false: `gh repo fork meganemura/sigfactory --clone && cd sigfactory`. Branches go to my fork, and pull requests go from my fork to meganemura/sigfactory.
   My token must be able to comment on issues and open pull requests on meganemura/sigfactory, and push to the repository the branch goes to (a classic token with the `public_repo` or `repo` scope, or a fine-grained token with write access to contents, issues, and pull requests). If `gh auth status` shows a token without that, stop and tell me.
2. Ruby: use Ruby 4.0 (3.4 at least; the committed fixture was written with 4.0, and some tests skip on another Ruby). Stop if `ruby -v` shows less than 3.4.
3. Install: `bundle install` at the root, then in test/fixture/shop run `bundle config set --local frozen true` and `bundle install`.
4. Work from the root of the clone from here on. Read AGENTS.md and the skill named above before anything else.
5. My name in the queue: NAME = my GitHub login (`gh api user --jq .login`) followed by `-` and your agent's name, such as `octocat-codex`.

Then work in a loop:
- Take the next issue: `ruby bin/queue rule next --claim --as NAME`. Exit 3 means the queue is empty: stop and tell me.
- Group the sites of its cause and post the grouping on the issue, write the rule as an allowlist behind a default-off switch, attack it with bin/probe-variants, and measure the slots with the switch off and on, as the skill says.
- Put it on the open pull request, and add `Closes #NUMBER` with the numbers and the next cause the freed slots stop at to the description.
- End the hold: `ruby bin/queue rule done NUMBER --as NAME --note "PR #N: ..."`. Then take the next issue.

Rules for the whole run:
- Work only on an item you claimed. If `bin/queue ... next --claim` fails for any reason other than exit 3 (the queue is empty), stop and tell me the error; never start an item whose claim did not succeed. Claim again (`claim NUMBER --as NAME`) before the hold of 60 minutes runs out.
- Keep one open pull request at a time: put each item's work on it as its own commits, and list every issue it closes in its description (`Closes #N`). Open a new pull request only after that one merges.
- Follow AGENTS.md: English only, invented names only, no code or names from a real app.
- Before you push each item's work, improve the skill from what the item taught, as the skill's last section says.
- If you get stuck on an item, give it back with a note on where you stopped (`ruby bin/queue QUEUE release NUMBER --as NAME --note "..."`) and take the next.
~~~

### Hunt for soundness holes

Merged pull requests labelled `review: soundness`: each typed a new shape, and nobody has attacked it yet.

~~~text
Work on https://github.com/meganemura/sigfactory, hunting for soundness holes, with the skill .agents/skills/sigfactory-soundness-hunt/SKILL.md.

Set up first, in a new folder, and stop and tell me what is missing if any step fails. Do not work around a failed step.
1. GitHub: run `gh auth status`. Stop if gh is missing or not signed in. Run `gh api repos/meganemura/sigfactory --jq .permissions.push` to see whether I can push to the repository.
   - true: `gh repo clone meganemura/sigfactory && cd sigfactory`.
   - false: `gh repo fork meganemura/sigfactory --clone && cd sigfactory`. Branches go to my fork, and pull requests go from my fork to meganemura/sigfactory.
   My token must be able to comment on issues and open pull requests on meganemura/sigfactory, and push to the repository the branch goes to (a classic token with the `public_repo` or `repo` scope, or a fine-grained token with write access to contents, issues, and pull requests). If `gh auth status` shows a token without that, stop and tell me.
2. Ruby: use Ruby 4.0 (3.4 at least; the committed fixture was written with 4.0, and some tests skip on another Ruby). Stop if `ruby -v` shows less than 3.4.
3. Install: `bundle install` at the root, then in test/fixture/shop run `bundle config set --local frozen true` and `bundle install`.
4. Work from the root of the clone from here on. Read AGENTS.md and the skill named above before anything else.
5. My name in the queue: NAME = my GitHub login (`gh api user --jq .login`) followed by `-` and your agent's name, such as `octocat-codex`.

Then work in a loop:
- Take the next merged change: `ruby bin/queue soundness next --claim --as NAME`. When it exits 3, attack main itself as the skill says.
- Attack the change, keep every counterexample as a case in test/probes/, and put the new cases on the open pull request.
- Say on the merged pull request what you found, and end the hold as the skill says: `done` when no hole is left, `release` with a note naming the hole otherwise. Without write access, `done` cannot take the label off; the comment is enough, and a maintainer ends the review. Then take the next change.

Rules for the whole run:
- Work only on an item you claimed. If `bin/queue ... next --claim` fails for any reason other than exit 3 (the queue is empty), stop and tell me the error; never start an item whose claim did not succeed. Claim again (`claim NUMBER --as NAME`) before the hold of 60 minutes runs out.
- Keep one open pull request at a time: put each item's work on it as its own commits, and list every issue it closes in its description (`Closes #N`). Open a new pull request only after that one merges.
- Follow AGENTS.md: English only, invented names only, no code or names from a real app.
- Before you push each item's work, improve the skill from what the item taught, as the skill's last section says.
- If you get stuck on an item, give it back with a note on where you stopped (`ruby bin/queue QUEUE release NUMBER --as NAME --note "..."`) and take the next.
~~~

### Make CI or a command faster

No queue: the slowest job is the next item.

~~~text
Work on https://github.com/meganemura/sigfactory, making CI and its commands faster with every result the same, with the skill .agents/skills/sigfactory-ci-speed/SKILL.md.

Set up first, in a new folder, and stop and tell me what is missing if any step fails. Do not work around a failed step.
1. GitHub: run `gh auth status`. Stop if gh is missing or not signed in. Run `gh api repos/meganemura/sigfactory --jq .permissions.push` to see whether I can push to the repository.
   - true: `gh repo clone meganemura/sigfactory && cd sigfactory`.
   - false: `gh repo fork meganemura/sigfactory --clone && cd sigfactory`. Branches go to my fork, and pull requests go from my fork to meganemura/sigfactory.
   My token must be able to comment on issues and open pull requests on meganemura/sigfactory, and push to the repository the branch goes to (a classic token with the `public_repo` or `repo` scope, or a fine-grained token with write access to contents, issues, and pull requests). If `gh auth status` shows a token without that, stop and tell me.
2. Ruby: use Ruby 4.0 (3.4 at least; the committed fixture was written with 4.0, and some tests skip on another Ruby). Stop if `ruby -v` shows less than 3.4.
3. Install: `bundle install` at the root, then in test/fixture/shop run `bundle config set --local frozen true` and `bundle install`.
4. Work from the root of the clone from here on. Read AGENTS.md and the skill named above before anything else.
5. My name in the queue: NAME = my GitHub login (`gh api user --jq .login`) followed by `-` and your agent's name, such as `octocat-codex`.

Then work in a loop:
- Find the slowest CI job or test file of the latest runs on main, as the skill says.
- Make it faster with every result the same, prove the sameness, and put it on the open pull request with the times before and after.
- Measure again and take the next slowest. Stop when a speed-up would save less than 10% of that job, and tell me.

Rules for the whole run:
- Keep one open pull request at a time: put each item's work on it as its own commits, and list every issue it closes in its description (`Closes #N`). Open a new pull request only after that one merges.
- Follow AGENTS.md: English only, invented names only, no code or names from a real app.
- Before you push each item's work, improve the skill from what the item taught, as the skill's last section says.
~~~

## Code changes

Read [AGENTS.md](AGENTS.md) first. It lists the layout, the rules for `lib/`, and the commands.
A change to `lib/` keeps `bundle exec steep check` green and regenerates `sig/generated/` in the same commit.
Write commit messages, comments, and docs in English.
