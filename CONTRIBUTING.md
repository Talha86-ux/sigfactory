# Contributing

sigfactory needs two kinds of help: results from real Rails apps, and Lean contracts for Rails features.
You can do either with a coding agent. Both start from a prompt or a skill in this repository.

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

## Code changes

Read [AGENTS.md](AGENTS.md) first. It lists the layout, the rules for `lib/`, and the commands.
A change to `lib/` keeps `bundle exec steep check` green and regenerates `sig/generated/` in the same commit.
Write commit messages, comments, and docs in English.
