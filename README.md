# sigfactory

[![CodeTriage calls typed](https://img.shields.io/endpoint?url=https://meganemura.github.io/sigfactory/badge-types.json)](https://meganemura.github.io/sigfactory/)
[![CodeTriage calls with a Lean model](https://img.shields.io/endpoint?url=https://meganemura.github.io/sigfactory/badge-features.json)](https://meganemura.github.io/sigfactory/)
[![Lean theorems](https://img.shields.io/endpoint?url=https://meganemura.github.io/sigfactory/badge-theorems.json)](https://meganemura.github.io/sigfactory/)

The badges come from [a daily run on CodeTriage](https://meganemura.github.io/sigfactory/), the first of the [target applications](docs/goals.md#target-applications), at a pinned commit. The page also shows the next ones. [verification/metrics](verification/metrics/README.md) says what each one counts.

Generate RBS signatures and JSON facts from Rails models. Steep checks your app against the signatures. Lean 4 experiments use both outputs to check enum types.

sigfactory reads the models of a booted Rails app and generates signatures for their columns and associations.
With those signatures, plain Steep refuses a misspelled column, a misspelled association, a value of the wrong type, and the id of another table.
`sigfactory check` runs Steep and says each of those refusals in the model's own words.
sigfactory also writes a skeleton of every other class and module the app defines, exact in its shape and untyped in everything else, so the first check of an app with no signatures of its own reports calls that cannot work, not classes that are not declared.

- [Generated signatures and Rails features](docs/signatures/README.md)
- [Diagnose calls and fix application RBS](docs/diagnostics/README.md)
- [Type rules and limitations](docs/rules/README.md)

## Requirements

Ruby 3.4 or later, and Steep 2.1. sigfactory is tested with Rails 8.1.4.1 and SQLite.

## Quick start

Add sigfactory to the app's Gemfile:

```ruby
group :development do
  gem "sigfactory", require: false
end
```

After `bundle install`, `bundle exec sigfactory init` takes the app from nothing to its first check in one command: [Commands](#commands) lists what it writes. The steps below do the same by hand.

sigfactory needs no RBS collection: it writes the signatures of Rails and of the other gems from the booted app, exact in shape and untyped where it has no type of its own. An app that has an `rbs_collection.yaml` keeps it, and sigfactory then builds on the signatures it brings and writes only what they leave out; [gem_rbs_collection](https://github.com/ruby/gem_rbs_collection) types more calls on Rails today than sigfactory does alone, and it is the app's to add and to install. Give Steep a target that reads `sig/sigfactory`:

```ruby
# Steepfile
target :app do
  signature "sig"
  check "app"
end
```

Write the signatures. sigfactory boots the app in a child process, reads its models and its other classes and modules, and writes one file for each:

```
$ bundle exec sigfactory rbs
wrote sig/sigfactory/address.rbs
wrote sig/sigfactory/application_record.rbs
wrote sig/sigfactory/comment.rbs
wrote sig/sigfactory/coupon.rbs
wrote sig/sigfactory/customer.rbs
wrote sig/sigfactory/dimensions.rbs
wrote sig/sigfactory/gift_coupon.rbs
wrote sig/sigfactory/labelled.rbs
wrote sig/sigfactory/labelled/class_methods.rbs
wrote sig/sigfactory/line_item.rbs
wrote sig/sigfactory/order.rbs
wrote sig/sigfactory/parcel.rbs
wrote sig/sigfactory/payments.rbs
wrote sig/sigfactory/payments/card_charge.rbs
wrote sig/sigfactory/payments/declined.rbs
wrote sig/sigfactory/restock.rbs
wrote sig/sigfactory/shipping_quote.rbs
wrote sig/sigfactory/upcase_string.rbs
```

Check the app. A misspelled column in a query is an error, with the name the model does have:

```ruby
Order.where(customer: @customer, staus: %w[paid shipped])
```

```
$ bundle exec sigfactory check
app/services/checkout.rb:17:37: [error] Order has no column staus. Did you mean status? (columns: id, customer_id, coupon_id, status, total, placed_at, note, created_at, updated_at)
1 diagnostic
```

The example app is in `test/fixture/shop`.

## Commands

Run each command from the app's root.

- `sigfactory init` takes an app from nothing to its first check. Each step does only what is missing, so a second run writes nothing, and it prints one line for each thing it wrote or found already there. It writes nothing in a directory with no `bin/rails`.
  1. With no `Steepfile`, it writes one with a single target that reads `sig` and checks whichever of `app` and `lib` the app has. A Steepfile that is there is never changed: when it reads no signature in `sig/sigfactory`, init prints the line to add.
  2. It writes no `rbs_collection.yaml` and installs nothing: it never reaches the network. When the app has a collection of its own that is not installed, it prints the command to run, `bundle exec rbs collection install`, and goes on.
  3. With no `config/sigfactory.rb`, it writes one with a commented-out `Sigfactory.attribute_type` line for each attribute type sigfactory does not know, so the app fills in two classes and uncomments it.
  4. It writes the facts and the signatures, as `sigfactory rbs` does. When it wrote the Steepfile in step 1, it adds the standard libraries the app needs to it, such as `library "net-http"`, and prints the line: with an RBS collection, each library that RBS ships signatures for, that the collection leaves out, and that the app leans on a class of, such as `Net::HTTP`; with no collection, each one the booted app can call, so plain Steep reads what sigfactory reads (see `sigfactory rbs`). A Steepfile that was there is not changed: for a target with no collection, init prints the `library` line that plain Steep needs, and a later run prints it again when the app has come to call another library.
  5. With no `.sigfactory/baseline.json`, it writes one, as `sigfactory baseline` does, and prints the diagnostics sigfactory rewrote and the count. When there is one, it prints what `sigfactory check` would. When the app has a collection that is not installed, or the Steepfile reads no signature in `sig/sigfactory`, it writes no baseline and says why.

  It ends with the files to commit and the two commands that matter from there. It exits 1 when it could not write the baseline, and 0 otherwise.
- `sigfactory facts [--json]` boots the app, reads its models, and writes `.sigfactory/facts.json`. With `--json` it also prints them. When the app does not boot, it prints the app's own error and one line that says so, and exits 1.
- `sigfactory rbs` writes `sig/sigfactory/` from the facts and the app's own signature files. It reads the app again only when a file the facts depend on changed since they were written: `db/schema.rb` or `db/structure.sql`, a Ruby file the app's autoloaders load, `config/sigfactory.rb`, `config/application.rb`, or `Gemfile.lock`. A change to one of the app's own signature files, the Steepfile, or `rbs_collection.lock.yaml` changes what sigfactory writes but not what the app holds, so sigfactory writes again without booting the app, unless the signature file now names a class, a method, or a constant the facts were not asked about: only the booted app can say whether it has one. So does a change to a file the Steepfile checks that the autoloaders do not load, such as a test, which sigfactory reads from its source on every run. sigfactory owns `sig/sigfactory/`: it removes a file that no class gives any more, and a second run writes nothing. It reads the library signatures the Steepfile names, so it needs the Steepfile. In a target that reads no RBS collection, it also reads the signatures RBS ships for each standard library the booted app can call, though the Steepfile does not name it: a library with a file the app has loaded, such as `json` or `tmpdir`, and one that is a gem of the app's bundle, such as `bigdecimal`. The Steepfile on disk stays as it is, and `sigfactory check` reads the same libraries. The app is asked with those libraries declared, so the first read of an app with no collection boots it twice. A collection's lock names the standard libraries itself. It keeps what they declare in `.sigfactory/cache/`, keyed by the path and the content of each library signature file it reads, so it parses them again only when one of them changed, such as after a change to `rbs_collection.lock.yaml`. That folder has its own `.gitignore`, because the key names files by their place on one machine. When one of the app's signature files does not parse, it prints the file and the parser's message, exits 1, and writes nothing.
- `sigfactory check [--json] [--frozen] [--no-baseline] [PATH ...]` brings the facts and the signatures up to date, then type checks the app with its Steepfile, in process. It prints each error and warning as `path:line:column: [severity] message`, then the count on stderr. It exits 0 when it printed none and 1 otherwise. A path limits the check to those files.
  - When `.sigfactory/baseline.json` is there, it hides the diagnostics the baseline holds, and the count says how many it hid: `3 diagnostics (84 in the baseline)`. A diagnostic sigfactory rewrote is always printed. When a file has more of one diagnostic than the baseline holds, the last ones in the file are printed. When the baseline holds a diagnostic that no longer occurs, or occurs fewer times, it says how many and `run sigfactory baseline` on stderr, and does not fail. With a path, it judges the baseline for those files only: a run that did not check a file cannot know whether its entries still occur.
  - With a baseline, each call whose receiver Steep types as untyped is a warning too: ``path:line:column: [warning] Steep cannot check the call to `METHOD`: its receiver is untyped``, with the id `Sigfactory::UntypedCall`. Steep checks neither the method nor the arguments of such a call. The baseline holds how many of these each file has for each method, so new code cannot add one that nobody sees, and a call that becomes typed makes the baseline stale. These are all the calls Steep cannot check, as `steep stats` counts them; `sigfactory unchecked` lists only the query calls among them, and why.
  - Code that Steep did not check is an error with the id `Sigfactory::NotChecked` and the kind `not_checked`, whatever the Steepfile says, and it never goes on the baseline. Steep reports it as a hint or not at all, so a run looks clean where nothing was checked: a file that does not parse, a file Steep stopped on (one wrong `@type` annotation is enough), and a node Steep raised an error on.
  - What the app's own signature files claim and the booted app denies is an error with the id `Sigfactory::FalseSignature`, at the place the signature writes it: [Where the app's own signatures are wrong](docs/diagnostics/README.md#where-the-apps-own-signatures-are-wrong) says what is compared. It has no kind, so the baseline holds it as any diagnostic sigfactory did not rewrite, and a signature fixed since makes the baseline stale. A path of a signature file selects its findings.
  - `--no-baseline` prints every diagnostic, and leaves out the untyped calls: an app starts with hundreds.
  - `--json` prints one object per diagnostic it would print as text: `path`, `line`, `column`, `severity`, `id`, and `message`, and for a rewritten one also `model`, `kind` (`missing_column`, `missing_association`, or `wrong_type`), `name`, and `suggestion`. Code Steep did not check has `kind` `not_checked`.
  - `--frozen` is for CI. It never boots the app: it reads the committed `.sigfactory/facts.json` and `sig/sigfactory/`, and exits 2 with the name of the file when either is stale, including the name of an input that changed, such as one of the app's own signature files. It also exits 2 when one of the app's own signature files names a class, a method, or a constant the committed facts were not asked about, and says where: `sigfactory: sig/order.rbs:3 names Order#total, which .sigfactory/facts.json does not answer; run sigfactory rbs`. It also exits 2 when the baseline holds a diagnostic that no longer occurs, so a baseline only shrinks. Commit all three.
- `sigfactory baseline` runs the check and writes `.sigfactory/baseline.json`: each diagnostic sigfactory did not rewrite, and each untyped call, as its path, its id, its message, and how many times it occurs, with no line number, so an edit above a diagnostic does not take it off the baseline. It prints the diagnostics it leaves out, which are the ones sigfactory rewrote, and the count, as the next check will. A second run with nothing changed writes nothing. A baseline that an older sigfactory wrote (format 1, without the untyped calls) cannot be read: run `sigfactory baseline` again. When the Steepfile reads no signature in `sig/sigfactory`, it writes nothing and exits 2: the baseline would hold what sigfactory's signatures explain.
- `sigfactory unchecked [--json] [PATH ...]` lists the query calls sigfactory could not check, and why, as far as that can be said for sure. It reads each call to a query method that only Active Record answers (`where`, `find_by`, `pluck`, `order`, `includes`, and the others `lib/sigfactory/registry.rb` does not mark as common Ruby names) with at least one argument, in the files the Steepfile checks. A call is checked when Steep types its receiver as a model, its relation, or its association proxy. When Steep types the receiver untyped, the call is listed as `path:line:column: METHOD is not checked: RECEIVER is untyped`, followed by what the receiver is when the syntax and Steep say so: an instance variable whose class declares no type for it, a parameter of a method with no signature or with only sigfactory's skeleton, a local variable, or what a method returns. A call on a receiver of any other type is not a query on a model and is not listed. A chain of calls on an untyped receiver is followed back to where it starts. On stderr it prints how many it checks, such as `checked 10 of 12 query calls`, and it exits 0. `--json` prints one object per call: `path`, `line`, `column`, `method`, `receiver`, `kind`, `name`, and `owner`, and `calls` and `models`, described below, when there are any.

  When the chain starts at a parameter, a local variable, or an instance variable, it also says which models answer every method the code calls on that variable directly: within its method for a parameter or a local variable, and within the instance methods of its class in the same file for an instance variable, which in a test include the blocks of `test`, `setup`, and `teardown`. A model answers what its facts give it: its attributes and aliases and its associations, with the methods Rails defines for each, an enum's `x?` and `x!`, its accessors, and the public instance methods that it, its superclasses, and the modules they include define or that Rails generates for them. In the example app:

  ```
  test/support/receipt_printer.rb:6:64: where is not checked: customer.orders is untyped; customer is a parameter of ReceiptPrinter#heading, and sigfactory's skeleton leaves it untyped; Customer is the only model that answers email and orders
  test/support/receipt_printer.rb:8:38: where is not checked: order.line_items is untyped; order is a parameter of ReceiptPrinter#lines, and sigfactory's skeleton leaves it untyped; LineItem and Order answer line_items and total
  ```

  `LineItem` answers `total` because it hands what it does not answer to its order with `delegate_missing_to`. It says nothing more when no model or more than three answer, when the variable is assigned more than once, as a reassigned parameter is, or when the code calls a query on it that a record does not answer, such as `order`, which says it holds a class or a relation. A method that Active Record gives every model, such as `save`, is in no model's facts, so a call to one leaves nothing to say. A model that hands unknown methods to an object sigfactory cannot name, by `delegate_missing_to` to a polymorphic association or by a `method_missing` of its own, answers only what its facts give it. This is a statement about the models, not a type: the value can be anything else that answers the same names, and sigfactory writes no signature from it. To have the call checked, declare the type in the app's own signature files, such as `def heading: (Customer customer) -> String` in a file under `sig/`. `--json` gives the names as `calls` and the models as `models`.
- `sigfactory untyped [--json]` lists what sigfactory leaves untyped, why, and what the app can do about it, by the class or module each belongs to. `--json` prints one object per entry: `owner`, `subject`, `reason`, and `fix`.

## Checking with scarp

[scarp](https://rubygems.org/gems/scarp) is a type checker written in Rust that reports what Steep 2.1 reports. When the scarp gem is in the bundle and has a binary for the platform, `sigfactory check`, `sigfactory baseline`, `sigfactory unchecked`, and `sigfactory init` type check with it, and print what they print with Steep. A check of the example app took 8.3 s with Steep and 1.2 s with scarp. Add the gem beside sigfactory:

```ruby
group :development do
  gem "sigfactory", require: false
  gem "scarp", require: false
end
```

scarp has a binary for macOS on Apple silicon and for Linux with glibc. On any other platform, and without the gem, sigfactory checks with Steep, which stays its dependency. `SIGFACTORY_CHECKER=steep` checks with Steep whatever is installed, and `SIGFACTORY_CHECKER=scarp` stops when scarp cannot run. scarp calls itself an experiment: where the two differ, Steep is right.

## How it works

`sigfactory facts` runs `lib/sigfactory/reflect.rb` inside the app through `bin/rails runner`, with the app's own bundle. Everything else reads the JSON it writes and never boots the app. `lib/sigfactory/declarations.rb` reads what the app's own signature files and the library signatures declare, `lib/sigfactory/outline.rb` reads the classes and modules of the checked code the autoloaders do not load from its source, `lib/sigfactory/signatures.rb` turns facts, those declarations, and those outlines into RBS, `lib/sigfactory/project.rb` is the one file that touches Steep, and `lib/sigfactory/scarp_project.rb` the one that reads scarp. Reflect also answers about each class, method, and constant the app's own signature files declare, which sigfactory hands it as a file of plain names, and `lib/sigfactory/false_signatures.rb` holds what those files claim to what the app answered.

## Help wanted

sigfactory is checked on a few public apps only. Two kinds of help move it forward, and a coding agent can do either:

- **Try it on your app.** [Try sigfactory on your app](docs/try-on-your-app.md) has a prompt that runs sigfactory in a throwaway branch, removes your app's names, and shows you the issue before it sends it.
- **Add a Lean contract for a Rails feature.** Each feature in [`verification/metrics/features/`](verification/metrics/features) with no model, or with no check on a target, is an open task. [CONTRIBUTING.md](CONTRIBUTING.md) says how to take one.

## License

MIT. See [LICENSE](LICENSE).

---

[Japanese](README.ja.md)
