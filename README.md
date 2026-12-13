# railscan (Rails Code Analyzer)

[![CodeTriage calls typed](https://img.shields.io/endpoint?url=https://meganemura.github.io/railscan/badge-types.json)](https://meganemura.github.io/railscan/)
[![CodeTriage calls with a Lean model](https://img.shields.io/endpoint?url=https://meganemura.github.io/railscan/badge-features.json)](https://meganemura.github.io/railscan/)
[![Lean theorems](https://img.shields.io/endpoint?url=https://meganemura.github.io/railscan/badge-theorems.json)](https://meganemura.github.io/railscan/)

The badges come from [a daily run on CodeTriage](https://meganemura.github.io/railscan/), the first of the [target applications](docs/goals.md#target-applications), at a pinned commit. The page also shows the next ones. [verification/metrics](verification/metrics/README.md) says what each one counts.

Generate RBS signatures and JSON facts from Rails models. Steep checks your app against the signatures. Lean 4 experiments use both outputs to check enum types.

railscan reads the models of a booted Rails app and generates signatures for their columns and associations.
With those signatures, plain Steep refuses a misspelled column, a misspelled association, a value of the wrong type, and the id of another table.
`railscan check` runs Steep and says each of those refusals in the model's own words.
railscan also writes a skeleton of every other class and module the app defines, exact in its shape and untyped in everything else, so the first check of an app with no signatures of its own reports calls that cannot work, not classes that are not declared.

- [Generated signatures and Rails features](docs/signatures/README.md)
- [Diagnose calls and fix application RBS](docs/diagnostics/README.md)
- [Type rules and limitations](docs/rules/README.md)

## Requirements

Ruby 3.3 or later, and Steep 2.1. railscan is tested with Rails 8.1.4.1 and SQLite.

## Quick start

Add railscan to the app's Gemfile:

```ruby
group :development do
  gem "railscan", require: false
end
```

After `bundle install`, `bundle exec railscan init` takes the app from nothing to its first check in one command: [Commands](#commands) lists what it writes. The steps below do the same by hand.

The signatures build on the Rails signatures of [gem_rbs_collection](https://github.com/ruby/gem_rbs_collection), so install those once with `bundle exec rbs collection init` and `bundle exec rbs collection install`. Then give Steep a target that reads `sig/railscan`:

```ruby
# Steepfile
target :app do
  signature "sig"
  check "app"
end
```

Write the signatures. railscan boots the app in a child process, reads its models and its other classes and modules, and writes one file for each:

```
$ bundle exec railscan rbs
wrote sig/railscan/address.rbs
wrote sig/railscan/application_record.rbs
wrote sig/railscan/comment.rbs
wrote sig/railscan/coupon.rbs
wrote sig/railscan/customer.rbs
wrote sig/railscan/dimensions.rbs
wrote sig/railscan/gift_coupon.rbs
wrote sig/railscan/labelled.rbs
wrote sig/railscan/labelled/class_methods.rbs
wrote sig/railscan/line_item.rbs
wrote sig/railscan/order.rbs
wrote sig/railscan/parcel.rbs
wrote sig/railscan/payments.rbs
wrote sig/railscan/payments/card_charge.rbs
wrote sig/railscan/payments/declined.rbs
wrote sig/railscan/restock.rbs
wrote sig/railscan/shipping_quote.rbs
wrote sig/railscan/upcase_string.rbs
```

Check the app. A misspelled column in a query is an error, with the name the model does have:

```ruby
Order.where(customer: @customer, staus: %w[paid shipped])
```

```
$ bundle exec railscan check
app/services/checkout.rb:17:37: [error] Order has no column staus. Did you mean status? (columns: id, customer_id, coupon_id, status, total, placed_at, note, created_at, updated_at)
1 diagnostic
```

The example app is in `test/fixture/shop`.

## Commands

Run each command from the app's root.

- `railscan init` takes an app from nothing to its first check. Each step does only what is missing, so a second run writes nothing, and it prints one line for each thing it wrote or found already there. It writes nothing in a directory with no `bin/rails`.
  1. With no `Steepfile`, it writes one with a single target that reads `sig` and checks whichever of `app` and `lib` the app has. A Steepfile that is there is never changed: when it reads no signature in `sig/railscan`, init prints the line to add.
  2. With no `rbs_collection.yaml`, it writes the one `rbs collection init` writes. When the collection is not installed, it runs `rbs collection install` in the bundle railscan runs in, which is the app's own when the app's Gemfile names railscan. When the install fails, it prints the install's output and what to run by hand, and goes on.
  3. With no `config/railscan.rb`, it writes one with a commented-out `Railscan.attribute_type` line for each attribute type railscan does not know, so the app fills in two classes and uncomments it.
  4. It writes the facts and the signatures, as `railscan rbs` does. When it wrote the Steepfile in step 1 and the app leans on a class of a standard library that RBS ships signatures for, such as `Net::HTTP`, it adds that library to the Steepfile, such as `library "net-http"`, and prints the line.
  5. With no `.railscan/baseline.json`, it writes one, as `railscan baseline` does, and prints the diagnostics railscan rewrote and the count. When there is one, it prints what `railscan check` would. When the collection is not installed or the Steepfile reads no signature in `sig/railscan`, it writes no baseline and says why.

  It ends with the files to commit, `.gem_rbs_collection/` for `.gitignore`, and the two commands that matter from there. It exits 1 when it could not write the baseline, and 0 otherwise.
- `railscan facts [--json]` boots the app, reads its models, and writes `.railscan/facts.json`. With `--json` it also prints them. When the app does not boot, it prints the app's own error and one line that says so, and exits 1.
- `railscan rbs` writes `sig/railscan/` from the facts and the app's own signature files. It reads the app again only when a file the facts depend on changed since they were written: `db/schema.rb` or `db/structure.sql`, a Ruby file the app's autoloaders load, `config/railscan.rb`, `config/application.rb`, or `Gemfile.lock`. A change to one of the app's own signature files, the Steepfile, or `rbs_collection.lock.yaml` changes what railscan writes but not what the app holds, so railscan writes again without booting the app, unless the signature file now names a class, a method, or a constant the facts were not asked about: only the booted app can say whether it has one. So does a change to a file the Steepfile checks that the autoloaders do not load, such as a test, which railscan reads from its source on every run. railscan owns `sig/railscan/`: it removes a file that no class gives any more, and a second run writes nothing. It reads the library signatures the Steepfile names, so it needs the Steepfile. It keeps what they declare in `.railscan/cache/`, keyed by the path and the content of each library signature file it reads, so it parses them again only when one of them changed, such as after a change to `rbs_collection.lock.yaml`. That folder has its own `.gitignore`, because the key names files by their place on one machine. When one of the app's signature files does not parse, it prints the file and the parser's message, exits 1, and writes nothing.
- `railscan check [--json] [--frozen] [--no-baseline] [PATH ...]` brings the facts and the signatures up to date, then type checks the app with its Steepfile, in process. It prints each error and warning as `path:line:column: [severity] message`, then the count on stderr. It exits 0 when it printed none and 1 otherwise. A path limits the check to those files.
  - When `.railscan/baseline.json` is there, it hides the diagnostics the baseline holds, and the count says how many it hid: `3 diagnostics (84 in the baseline)`. A diagnostic railscan rewrote is always printed. When a file has more of one diagnostic than the baseline holds, the last ones in the file are printed. When the baseline holds a diagnostic that no longer occurs, or occurs fewer times, it says how many and `run railscan baseline` on stderr, and does not fail. With a path, it judges the baseline for those files only: a run that did not check a file cannot know whether its entries still occur.
  - With a baseline, each call whose receiver Steep types as untyped is a warning too: ``path:line:column: [warning] Steep cannot check the call to `METHOD`: its receiver is untyped``, with the id `Railscan::UntypedCall`. Steep checks neither the method nor the arguments of such a call. The baseline holds how many of these each file has for each method, so new code cannot add one that nobody sees, and a call that becomes typed makes the baseline stale. These are all the calls Steep cannot check, as `steep stats` counts them; `railscan unchecked` lists only the query calls among them, and why.
  - Code that Steep did not check is an error with the id `Railscan::NotChecked` and the kind `not_checked`, whatever the Steepfile says, and it never goes on the baseline. Steep reports it as a hint or not at all, so a run looks clean where nothing was checked: a file that does not parse, a file Steep stopped on (one wrong `@type` annotation is enough), and a node Steep raised an error on.
  - What the app's own signature files claim and the booted app denies is an error with the id `Railscan::FalseSignature`, at the place the signature writes it: [Where the app's own signatures are wrong](docs/diagnostics/README.md#where-the-apps-own-signatures-are-wrong) says what is compared. It has no kind, so the baseline holds it as any diagnostic railscan did not rewrite, and a signature fixed since makes the baseline stale. A path of a signature file selects its findings.
  - `--no-baseline` prints every diagnostic, and leaves out the untyped calls: an app starts with hundreds.
  - `--json` prints one object per diagnostic it would print as text: `path`, `line`, `column`, `severity`, `id`, and `message`, and for a rewritten one also `model`, `kind` (`missing_column`, `missing_association`, or `wrong_type`), `name`, and `suggestion`. Code Steep did not check has `kind` `not_checked`.
  - `--frozen` is for CI. It never boots the app: it reads the committed `.railscan/facts.json` and `sig/railscan/`, and exits 2 with the name of the file when either is stale, including the name of an input that changed, such as one of the app's own signature files. It also exits 2 when one of the app's own signature files names a class, a method, or a constant the committed facts were not asked about, and says where: `railscan: sig/order.rbs:3 names Order#total, which .railscan/facts.json does not answer; run railscan rbs`. It also exits 2 when the baseline holds a diagnostic that no longer occurs, so a baseline only shrinks. Commit all three.
- `railscan baseline` runs the check and writes `.railscan/baseline.json`: each diagnostic railscan did not rewrite, and each untyped call, as its path, its id, its message, and how many times it occurs, with no line number, so an edit above a diagnostic does not take it off the baseline. It prints the diagnostics it leaves out, which are the ones railscan rewrote, and the count, as the next check will. A second run with nothing changed writes nothing. A baseline that an older railscan wrote (format 1, without the untyped calls) cannot be read: run `railscan baseline` again. When the Steepfile reads no signature in `sig/railscan`, it writes nothing and exits 2: the baseline would hold what railscan's signatures explain.
- `railscan unchecked [--json] [PATH ...]` lists the query calls railscan could not check, and why, as far as that can be said for sure. It reads each call to a query method that only Active Record answers (`where`, `find_by`, `pluck`, `order`, `includes`, and the others `lib/railscan/registry.rb` does not mark as common Ruby names) with at least one argument, in the files the Steepfile checks. A call is checked when Steep types its receiver as a model, its relation, or its association proxy. When Steep types the receiver untyped, the call is listed as `path:line:column: METHOD is not checked: RECEIVER is untyped`, followed by what the receiver is when the syntax and Steep say so: an instance variable whose class declares no type for it, a parameter of a method with no signature or with only railscan's skeleton, a local variable, or what a method returns. A call on a receiver of any other type is not a query on a model and is not listed. A chain of calls on an untyped receiver is followed back to where it starts. On stderr it prints how many it checks, such as `checked 10 of 12 query calls`, and it exits 0. `--json` prints one object per call: `path`, `line`, `column`, `method`, `receiver`, `kind`, `name`, and `owner`, and `calls` and `models`, described below, when there are any.

  When the chain starts at a parameter, a local variable, or an instance variable, it also says which models answer every method the code calls on that variable directly: within its method for a parameter or a local variable, and within the instance methods of its class in the same file for an instance variable, which in a test include the blocks of `test`, `setup`, and `teardown`. A model answers what its facts give it: its attributes and aliases and its associations, with the methods Rails defines for each, an enum's `x?` and `x!`, its accessors, and the public instance methods that it, its superclasses, and the modules they include define or that Rails generates for them. In the example app:

  ```
  test/support/receipt_printer.rb:6:64: where is not checked: customer.orders is untyped; customer is a parameter of ReceiptPrinter#heading, and railscan's skeleton leaves it untyped; Customer is the only model that answers email and orders
  test/support/receipt_printer.rb:8:38: where is not checked: order.line_items is untyped; order is a parameter of ReceiptPrinter#lines, and railscan's skeleton leaves it untyped; LineItem and Order answer line_items and total
  ```

  `LineItem` answers `total` because it hands what it does not answer to its order with `delegate_missing_to`. It says nothing more when no model or more than three answer, when the variable is assigned more than once, as a reassigned parameter is, or when the code calls a query on it that a record does not answer, such as `order`, which says it holds a class or a relation. A method that Active Record gives every model, such as `save`, is in no model's facts, so a call to one leaves nothing to say. A model that hands unknown methods to an object railscan cannot name, by `delegate_missing_to` to a polymorphic association or by a `method_missing` of its own, answers only what its facts give it. This is a statement about the models, not a type: the value can be anything else that answers the same names, and railscan writes no signature from it. To have the call checked, declare the type in the app's own signature files, such as `def heading: (Customer customer) -> String` in a file under `sig/`. `--json` gives the names as `calls` and the models as `models`.
- `railscan untyped [--json]` lists what railscan leaves untyped, why, and what the app can do about it, by the class or module each belongs to. `--json` prints one object per entry: `owner`, `subject`, `reason`, and `fix`.

## Checking with scarp

[scarp](https://rubygems.org/gems/scarp) is a type checker written in Rust that reports what Steep 2.1 reports. When the scarp gem is in the bundle and has a binary for the platform, `railscan check`, `railscan baseline`, `railscan unchecked`, and `railscan init` type check with it, and print what they print with Steep. A check of the example app took 8.3 s with Steep and 1.2 s with scarp. Add the gem beside railscan:

```ruby
group :development do
  gem "railscan", require: false
  gem "scarp", require: false
end
```

scarp has a binary for macOS on Apple silicon and for Linux with glibc. On any other platform, and without the gem, railscan checks with Steep, which stays its dependency. `RAILSCAN_CHECKER=steep` checks with Steep whatever is installed, and `RAILSCAN_CHECKER=scarp` stops when scarp cannot run. scarp calls itself an experiment: where the two differ, Steep is right.

## How it works

`railscan facts` runs `lib/railscan/reflect.rb` inside the app through `bin/rails runner`, with the app's own bundle. Everything else reads the JSON it writes and never boots the app. `lib/railscan/declarations.rb` reads what the app's own signature files and the library signatures declare, `lib/railscan/outline.rb` reads the classes and modules of the checked code the autoloaders do not load from its source, `lib/railscan/signatures.rb` turns facts, those declarations, and those outlines into RBS, `lib/railscan/project.rb` is the one file that touches Steep, and `lib/railscan/scarp_project.rb` the one that reads scarp. Reflect also answers about each class, method, and constant the app's own signature files declare, which railscan hands it as a file of plain names, and `lib/railscan/false_signatures.rb` holds what those files claim to what the app answered.

## License

MIT. See [LICENSE](LICENSE).

---

[Japanese](README.ja.md)
