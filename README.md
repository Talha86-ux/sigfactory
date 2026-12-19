# sigfactory

[![Methods with a type](https://img.shields.io/endpoint?url=https://meganemura.github.io/sigfactory/badge-typed-methods.json)](https://meganemura.github.io/sigfactory/)
[![False findings](https://img.shields.io/endpoint?url=https://meganemura.github.io/sigfactory/badge-false-lines.json)](https://meganemura.github.io/sigfactory/)
[![Lean theorems](https://img.shields.io/endpoint?url=https://meganemura.github.io/sigfactory/badge-theorems.json)](https://meganemura.github.io/sigfactory/)

The badges and [the dashboard](https://meganemura.github.io/sigfactory/) come from the scheduled runs on the [target applications](docs/goals.md#target-applications), each at a pinned commit; the badges show CodeTriage, the first of them. [docs/metrics.md](docs/metrics.md) defines each number.

sigfactory reads the models of a booted Rails app and generates RBS signatures (and JSON facts) for their columns and associations. With those signatures, plain Steep refuses a misspelled column, a misspelled association, a value of the wrong type, and the id of another table. `sigfactory check` runs Steep and rewrites each of those refusals in the model's own words.

It also writes a skeleton of every other class and module the app defines—exact in shape and `untyped` in everything else—so the first check of an app with no signatures of its own reports calls that cannot work, not undeclared classes. Lean 4 experiments also use both outputs to verify Rails type contracts.

## Documentation

- [Commands](docs/commands/README.md) — CLI reference (`init`, `rbs`, `check`, `baseline`, `unchecked`, `untyped`, `facts`)
- [Generated signatures and Rails features](docs/signatures/README.md) — skeletons, Rails features, tests, and block self types
- [Diagnose calls and fix application RBS](docs/diagnostics/README.md) — rewritten query errors and false signature checks
- [Type rules and limitations](docs/rules/README.md) — read/write types, custom types, and what stays untyped

## Requirements

Ruby 3.4 or later, and Steep 2.1. sigfactory is tested with Rails 8.1.4.1 and SQLite.

## Quick start

Add sigfactory to the app's Gemfile:

```ruby
group :development do
  gem "sigfactory", require: false
end
```

Install the bundle and run `init` to take the app from nothing to its first check in one command:

```sh
bundle install
bundle exec sigfactory init
```

sigfactory needs no RBS collection: it generates signatures for Rails and other gems from the booted app, exact in shape and `untyped` where it has no type of its own. If your app already has an `rbs_collection.yaml`, sigfactory builds on top of it and writes only what it leaves out.

To set up by hand instead, add a `Steepfile` that reads `sig`, then run `sigfactory rbs` and `sigfactory check`:

```ruby
# Steepfile
target :app do
  signature "sig"
  check "app"
end
```

```sh
bundle exec sigfactory rbs
bundle exec sigfactory check
```

A misspelled column in a query is reported as an error, with the closest column name the model has:

```ruby
Order.where(customer: @customer, staus: %w[paid shipped])
```

```
$ bundle exec sigfactory check
app/services/checkout.rb:17:37: [error] Order has no column staus. Did you mean status? (columns: id, customer_id, coupon_id, status, total, placed_at, note, created_at, updated_at)
1 diagnostic
```

The example app is in `test/fixture/shop`.

### Choosing what to check

All five switches start off.
Set one at a time in `config/sigfactory.rb`, for example `Sigfactory.check_templates = true`.
To get types for more calls in files you already check, start with `types_from_bodies`.
To find problems in more files, choose the rows for those files.

| Switch | What changes | Extra seconds | Errors | Warnings |
| --- | --- | ---: | ---: | ---: |
| All off | Check the files in the Steepfile | 0 | 1 | 2 |
| `types_from_bodies` | Use method bodies, assignments and calls to infer results, instance variables and parameters in the generated RBS | 8.71 | 1 | 2 |
| `check_templates` | Check compiled views and routes and report problems on the original lines | 5.31 | 1 | 3 |
| `check_tests` | Check calls in `test/` and `spec/` without running the tests | 4.90 | 1 | 2 |
| `check_db` | Check migrations and schema files in `db/`, including column calls | 10.89 | 1 | 2 |
| `check_scripts` | Check other Ruby files, including initializers, Rake tasks and scripts | 11.46 | 5 | 4 |

We ran `sigfactory check --no-baseline --json` on the example shop with Ruby 4.0 and scarp 0.2.0.
No real app names or data appear in this comparison.
The default took 3.15 seconds.
We timed the first check on three fresh copies per setting and compared the medians.
The extra time includes refreshing the saved facts after a configuration change.
The counts include all diagnostics.
Some can come from missing types, such as the report that `resources` is unknown in the shop's routes.

To check the app's tests too without changing the Steepfile, add `Sigfactory.check_tests = true` to `config/sigfactory.rb`.
The checker then reads `test/` and `spec/` in the target that checks `app/`, from the Steepfile's text, and the file on disk stays as it is.
Where no target or several check `app/`, or the Steepfile's text does not show the target's block under its name, no target reads them, and `sigfactory untyped` says why.
Off by default, because a test calls helpers that sigfactory does not type yet.
A gem that a test helper requires can mix its methods into classes that were there before it, as Mocha mixes `stubs` and `expects` into every object.
That is true in the test process only, so sigfactory writes it under `sig/sigfactory/_tests/`, and the tests are then checked in a target of their own, a copy of the one that checks `app/` that reads that folder too.
The target that checks `app/` never reads it.
A Steepfile that `sigfactory init` writes ignores that folder, so a plain `steep check` of `app/` does not read it either.

`Sigfactory.check_db = true` does the same for `db/`, the migrations and the schema files, in the same target.
A migration calls the schema statements through `method_missing`, which sends them to the connection.
Where every database configuration names one adapter and the migration strategy is Active Record's own, sigfactory declares the adapter's methods on the migration, types the block of `create_table` and `change_table` with what the adapter makes, and types the self of `ActiveRecord::Schema[8.1].define`, so `t.strng` and `add_colum` are check lines.
Elsewhere the statements are not declared, and each one is a check line.
Off by default.

`Sigfactory.check_tasks = true` adds only `lib/tasks/**/*.rake` to the target that checks the app. It is off by default.

`Sigfactory.check_scripts = true` does the same for the other Ruby files of the app, in the same target.

Set `Sigfactory.check_config = true` to read just the Ruby files under
`config/` in addition to the usual files. It leaves out `routes.rb` and
`sigfactory.rb`. With both switches on, the checker reads each file once.
Only `check_config` tells the checker to use the application as self in
`Rails.application.configure` when the booted application inherits the
reviewed method. An initializer keeps the receiver its own code gives it.
The switch is off by default.

A Rake file is read as Rake runs it, on Ruby's main object with Rake's DSL, so `task` and `namespace` are calls on self there.
These include `config/`, `lib/`, Rake tasks, the `Rakefile`, `config.ru`, and the scripts in `bin/` and `script/` that start with a Ruby shebang.
This starts off because these files call Rails and Rake through methods that sigfactory does not type yet.

When a helper requires `rspec/rails`, a group with a literal `type:` gets the matching request, controller, helper, routing or feature module where the checked configuration holds.
A direct call to `config.infer_spec_type_from_file_location!` in the helper lets the folder supply a missing type.
A computed type stays unknown.
`sigfactory untyped` explains why a group has no module.

### A gem with no Rails app

In a folder with exactly one `*.gemspec` and no `bin/rails`, `init`, `rbs`, `check`, and `untyped` read the project from its text and run none of its code. The Steepfile is read as Steep reads it. sigfactory writes an `untyped` skeleton of each class and module the checked files define: its methods, its constants, and, for a `Struct.new` or `Data.define` class with literal members, its readers and `new`. It gives no type of its own yet. `sigfactory untyped` lists what the text does not settle, such as a `define_method`, a `def` in a block, or a `method_missing`. `config/sigfactory.rb` is read for its switches as written, and each takes `true` or `false`.

## Commands

Run each command from the app's root. See [Commands](docs/commands/README.md) for all flags, exit codes, and details.

| Command | Description |
| --- | --- |
| `sigfactory init` | Set up `Steepfile`, `config/sigfactory.rb`, facts, RBS, and `.sigfactory/baseline.json` in one step |
| `sigfactory rbs` | Write `sig/sigfactory/` from facts and the app's own signature files (boots the app only when inputs changed) |
| `sigfactory check [PATH ...]` | Update facts and RBS, then type check with Steep (`--json`, `--frozen`, `--no-baseline`) |
| `sigfactory baseline` | Record existing unrewritten diagnostics and untyped calls in `.sigfactory/baseline.json` |
| `sigfactory unchecked [PATH ...]` | List query calls sigfactory could not check because the receiver is `untyped`, with candidate models |
| `sigfactory untyped` | List what sigfactory leaves `untyped`, why, and how to fix it. The classes of gems that no signature declares are counted by gem; `--all` lists each |
| `sigfactory untyped --roots` | Rank first causes by the number of calls with an untyped receiver. Each call counts once, at the first loss of type in its receiver chain. This does not predict how many calls a signature would fix. Use `--json` for one object per row. |
| `sigfactory assumed [PATH ...]` | List what `check` let pass on something it took for granted, such as that a method of a model runs on a saved record, and what each shipped type takes for granted. Where one of those does not hold in the app, copy its sentence into `config/sigfactory.rb` as `Sigfactory.does_not_hold "..."`, and the types that stand on it stay untyped |
| `sigfactory templates DIR` | Write the app's templates as Ruby, each line at its template line, and the Ruby files the checker reads with notes, with the calls the checker found in them, for a rename tool to read (`templates.json`, the compiled files, `noted/`, `calls.json`) |
| Router calls in `DIR` | On Rails 8 and later, `routes` in `templates.json` lists the compiled files. Each action call stays on the line where Rails drew its route. `unsettled_routes` lists destinations left out and why. Each view lists its possible actions in `default_render`. Turn on `check_templates` to check the calls too. |
| `sigfactory checked [--frozen] DIR` | The same texts (with `--frozen`, reuse the facts and signatures as in `check --frozen`), with the templates only where `check_templates` is on: what `check` reads in place of the files. Its Steepfile is the effective one with every Ruby file of the app checked (the tests, `db/`, `config/`, Rake tasks, and scripts), so a rename tool sees every call |

| `sigfactory facts [--json]` | Boot the app, read its models, and write `.sigfactory/facts.json` |

## Checking with scarp

[scarp](https://rubygems.org/gems/scarp) is a type checker written in Rust that reports what Steep 2.1 reports. When the `scarp` gem is in the bundle and has a binary for the platform (Apple silicon macOS or glibc Linux), `sigfactory check`, `baseline`, `unchecked`, and `init` use it automatically. A check of the example app took 8.3 s with Steep and 1.2 s with scarp.

```ruby
group :development do
  gem "sigfactory", require: false
  gem "scarp", require: false
end
```

On any other platform, or without the gem, sigfactory uses Steep. `SIGFACTORY_CHECKER=steep` forces Steep, and `SIGFACTORY_CHECKER=scarp` stops if scarp cannot run. Where the two differ, Steep is authoritative.

## How it works

`sigfactory facts` runs `lib/sigfactory/reflect.rb` inside the app via `bin/rails runner`, using the app's own bundle. Everything else reads the JSON it writes and never boots the app:

- `lib/sigfactory/declarations.rb` reads the app's own signature files and library signatures.
- `lib/sigfactory/outline.rb` reads non-autoloaded checked code (such as tests) from source with Prism.
- `lib/sigfactory/signatures.rb` generates RBS from facts, declarations, and outlines.
- `lib/sigfactory/false_signatures.rb` compares what the app's signature files claim against what the booted app reports.
- `lib/sigfactory/project.rb` and `lib/sigfactory/scarp_project.rb` interface with Steep and scarp.
- `lib/sigfactory/results.rb` turns the types the checker gives the bodies of the app's own methods into their result types, when `config/sigfactory.rb` turns that on (off by default; see [Result types from the method bodies](docs/signatures/README.md#result-types-from-the-method-bodies)).

## Help wanted

sigfactory is tested on a few public apps only. Three kinds of help move it forward, and a coding agent can do each:

- **Try it on your app.** [Try sigfactory on your app](docs/try-on-your-app.md) has a prompt that runs sigfactory in a throwaway branch, strips your app's names, and shows you the issue before sending it.
- **Add a Lean contract for a Rails feature.** Each feature in [`verification/metrics/features/`](verification/metrics/features) with no model, or with no check on a target, is an open task. [CONTRIBUTING.md](CONTRIBUTING.md) explains how to take one.
- **Let your agent work a queue.** [CONTRIBUTING.md](CONTRIBUTING.md#3-let-your-agent-work-a-queue) has prompts that take an issue of a queue (a contract to write, a typing rule to add, a merged change to attack), do it with the repository's skill, open a pull request, and take the next one.

## License

MIT. See [LICENSE](LICENSE).

---

[Japanese](README.ja.md)
