# Contracts in folders of their own

A contract here is one folder. The pipeline finds the folder, and no shared file names the contract.
Two sessions that add two contracts change no file in common, but for one sorted line a method in [the reviewed list](../metrics/premises.lock.json).

Most contracts still sit in the area directories beside this one ([the index](../README.md#layout)), each with lines of its own in `pipeline/chain.rb` and `pipeline/run.sh`.
They move here one at a time. A new contract starts here.

[INDEX.md](INDEX.md) lists the contracts that are here, in the order the pipeline runs them, each with what its head says: what it is about, the lines it stands on, where its conformance runs, and what it takes for true.
Nobody writes that page by hand. `ruby verification/contracts/list.rb --index > verification/contracts/INDEX.md` writes it from the heads, and a test in `contracts_test.rb` fails when the page says another thing than the heads do.

## Where a contract goes

```
contracts/
  gems/<gem name>/<contract>/    what the code of one gem gives: actionpack, activerecord, devise, ...
  shapes/<rule>/                 what a shape of code gives in any application: a reader, a delegate, ...
```

- `gems/` is one flat list. The gems of Rails and every other gem sit side by side, each under the name its Gemfile.lock gives it.
- A contract under `gems/<gem name>/` runs only for an application whose lock holds that gem.
- A contract that reads several gems goes under the gem that defines the method it types.
- `shapes/` holds rules that are true of Ruby code of a given shape, whoever wrote it. Nothing about one application goes here or anywhere in this repository.
- A contract has one name, in lower case with underscores, and no other contract has it: the name is a file name, a Ruby constant, a Lean module, the name of the conformance in the run evidence, and a folder of the output.
  A name whose constant is one of Ruby's own, such as `numeric` or `time`, is refused when the folder loads: inside `module Contracts` it would hide Ruby's class. Name the contract by what it types.

## What a folder holds

For a contract named `stamp_reader` (constant `StampReader`):

| File | What it is | Needed |
| --- | --- | --- |
| `README.md` | What the contract claims, what it stands on, and what it assumes | yes |
| `stamp_reader.rb` | `Contracts::StampReader`, the contract class: what it stands on, what it writes, the uses that must pass and fail, and what Lean decides | yes |
| `StampReader.lean` | The Lean model: a theorem for every application, and a checker for what differs by application | yes |
| `stamp_reader_conformance.rb` | Runs the application's own gems: the model's cases, or what the contract must see before it writes | when the model prints cases, or the contract reads facts of the gems |
| `*_test.rb` | Tests, among them the one that shows the certificate can fail | yes |

A model may import a file of [`shared/`](shared/) by its bare name (`import Names`): `Contracts.models` puts the shared files a model imports ahead of it, and `lean_build.rb` builds each once a run. [`shared/Names.lean`](shared/Names.lean) compares names as numbers, which the kernel does at once where it compares strings byte by byte; a checker over long lists of names uses it, with a lemma that it decides the same as the checker over the names.

These are the five parts of a contract: when it applies (the premises), what it writes (the RBS), why that is right (the Lean theorem and checker), whether the gems agree (the conformance), and the test that fails when the type is taken away.
[`gems/actionpack/strong_parameters/`](gems/actionpack/strong_parameters) is the one to copy.

## A reader

A reader is a file of [`../readers/`](../readers): a text or a schema of an application or a gem in, plain values out.
Its code names no stage of the pipeline, no contract, and no report, so any contract, stage, or test can use it.
A contract loads one with one short line, after `contract.rb`, which puts `verification/` on the load path:

```ruby
require_relative "../../../contract"
require "readers/class_body"
```

A file that is no contract, such as a stage or a test, loads a reader with `require_relative` and its path.

## The contract class

Every contract is written in one form ([`contract.rb`](contract.rb)): a class that inherits from `Contracts::Contract`, with a head and three methods.

```ruby
module Contracts
  class StampReader < Contract
    about "A stamp's code: the reader gives the string the stamp was made with."
    after "numeric_parsers"                 # optional, see "Order"

    stands_on "parcel_post", "lib/parcel_post/stamp.rb" => ["ParcelPost::Stamp#code: @code"]
    at_run_time "ParcelPost::Stamp::KINDS", :argument
    observed_by "stamp_reader_conformance"
    assumes "no file of the application reopens ParcelPost::Stamp"

    def self.write(page)
      page.stop("the application has no stamp") if page.files.none? { |path, _| path.start_with?("app/stamps/") }
      page.add("class ::ParcelPost::Stamp\n  def code: () -> ::String\nend\n")
      page.note(stamps: 1)
    end

    def self.examples(probe, _report)
      probe.accepts "stamp.code", stamp: "::ParcelPost::Stamp", as: "::String"
      probe.refuses "stamp.code", stamp: "::ParcelPost::Stamp", as: "::Integer"
    end

    def self.certify(lean, report, signatures)
      lean.decide "accepts", lean.words(report.fetch("kinds")), about: "kinds"
    end
  end
end
```

The head says what the contract stands on, in words that every tool reads from the loaded class:

| Word | What it says |
| --- | --- |
| `about` | In one sentence, what the contract types |
| `after` | The stage of the pipeline, or the contract, whose signatures it reads |
| `stands_on` | The gem, its files, and the marker lines the contract reads, each named by its method. A block gives more evidence of one file, or nil when the file does not say what the contract needs |
| `derives` | A premise that the contract reads from the locked code itself on each run, in place of a marker line. The block of `stands_on` does the reading |
| `stands_on ..., partial: true` | Each text is a part of its line, where the rest of the line is not what the contract reads (the arguments of a call that go on to the next line). Without it a text is a whole line. Write a whole line where one says it: a part can also be found on a line that is not the one meant |
| `stands_on ..., loaded: false` | The contract's conformance does not load these files: it does by itself what the lines do, such as registering the type that a gem's engine registers at boot. The lines are held by the locked archive alone, and the conformance runs in a bundle that does not hold the gem. Without it a conformance runs nothing where the bundle lacks a gem of the plan |
| `stands_on ..., where_loaded: true` | Each file is one of several that an app loads one of, as the schema statements of each database adapter. The gem holds a type that stands on them where the app cannot load a method's owner, and holds the app to the body of each one it loads. The gem must settle the one the app runs before the type stands on it |
| A marker that is a choice of paths | `[["A#x: ...", "A#y: ..."], ["A#x: ...", "A#z: ..."]]` among the lines of one file: the lines of the path a lock takes stand together, as one version of the gem reaches a method that another does without. The gem holds a type that stands on a method only some paths, or only a part, name where the gem's file has no def of it, and holds the app to the body of each one it has |
| `stands_on ..., part: :name` | Lines that only a part of the contract stands on. The contract writes without them, asks `page.part?(:name)`, and leaves the part out where the lock does not hold the lines. The plan and the report hold the evidence of the parts that stand, and the report names them as `parts` |
| `at_run_time` | A value that the reviewed methods read while they run, and how the contract holds it: `:argument`, or `guarded:`, `assumed:`, `free:` with the reason |
| `observed_by` | The conformances that run the methods the contract reads |
| `assumes` | What the contract takes for true of an application without a check |
| `certifies_with` | The contracts whose Lean models the certificate uses beside the contract's own, where a checker that another model proves decides on lines this contract wrote. `certify` names such a checker as `lean.of("routes", "sameCases")` |
| `gives` | A type the gem ships for one method of a library, as `gives "Owner#name", TYPE, by: ["Owner#name"]`, with `defined_by:` and `shape:` for a method a statement defines, or `reads:` for Ruby's own reader of a variable, with `writers:` naming its public writers. See "What the gem ships" |
| `guards` | A callback of a library that stops the request unless a reader holds a value, as `guards "Owner#authenticate_%{scope}!", reader:, test:, type:, ...`. In a def that every way in reaches only after it, the gem reads the reader as `type`, with no nil. See "What the gem ships" |
| `answers` | A type the gem ships for a name a library answers in method_missing, which no def holds, as `answers "Owner#%{accessor}", TYPE, by:, answered_by:, enabled_by:, required:, expands:, overridden_by:`. The gem declares it in the skeleton of the owner where the checked code runs `enabled_by` in the owner's body, or, with no `enabled_by:`, wherever the owner has a skeleton. See "What the gem ships" |
| `helper_tests` | A test class of a library whose direct subclasses include the helper module they test, as `helper_tests "ActionView::TestCase", by: [...]`. The gem reads a test of such a subclass with the helper's methods only where the app holds the reviewed bodies of every method of `by:`; elsewhere `sigfactory untyped` says which one does not hold |
| `routed_tests` | A test class of a library whose instances answer the app's route helpers, as `routed_tests "ActionDispatch::IntegrationTest", by: [...]`. The gem gives the route helpers to the tests of its direct subclasses only where the app holds the reviewed bodies of every method of `by:`; elsewhere `sigfactory untyped` says which one does not hold |

The three methods:

- `write(page)` adds the signatures. `page.add(text)` adds RBS, `page.note(facts)` keeps facts of this run for the report, and `page.stop(reason)` ends the contract for this run with nothing added and the reason in the report (`unresolved:`).
  `page.rewrite { |text| ... }` changes the signatures of the stages before, for a contract that adds a member to an interface that one of them declared. Use `add` where a class can be opened again.
  `page.files` is the application's checked files by path, `page.report` what the stages before found, `page.wrote("its_name")` the report of a folder contract before this one when it wrote in this run and nil when it did not, `page.text` the signatures so far, `page.written` those signatures to ask about one declaration (a class declared inside a module is found by its full name), and `page.sources` the evidence of the files the contract stands on.
  `page.annotate(path, line, note)` puts a note for the checker at the end of one line of a checked file: a type assertion (`"#: ::Integer"`) or an annotation (`"# @type ivar @stamp: ::Stamp"`). The contract changes what the checker reads there and not the signatures. The note is a comment, so no line and no column moves, and the contract sees first that the line can take it: `page.takes_note?(path, line, after: column)` says whether nothing but space follows that column of the line, so a line that ends in a comment, or in a note of this contract, takes none. `page.checked` is the files as the checker reads them at the contract's place, with the notes of the stages and contracts before and of this contract so far; `page.files` stays the application's own text. The pipeline hands those files on at the places that say so (`contracts.stage(place, ..., checked: files) { |text, files| measure(files, text) }`), gives them back with the notes as a third value, and measures again after a note. Those are the files after the last contract of the place; `contracts.checked("its_name")` gives them as they stood after one contract in the middle. The report holds the notes as `annotations`.
  `page.when_saved(owner, reader, written:, gives:, because:)` says what one reader gives once its record is saved, where that is more than the reader's type says: a reader that is nil only on a record from `new`. It adds no signature. See "The saved world".
  A contract that adds a line stands on its premises: the page reads the locked files by their markers and stops the contract when one method may not stand.
- `examples(probe, report)` names uses of the signatures: `probe.accepts "expression", name: "type", as: "result type"` must pass the checker, and `probe.refuses` must fail it, with `because:` for a diagnostic other than a wrong result type. Each run then shows that the signature refuses a wrong use.
  `probe.inherits "::Some::TestCase"` puts the uses in a class that inherits, for calls of its own methods, and `probe.with(ruby:, rbs:)` adds declarations that the uses need.
- `self.probe(text, report, checked)`, where a use must stand inside the application's own code and not in a class of its own, gets the signatures after the contract, its report with symbols for keys, and the checked files with its notes. It puts its uses in a copy of those files, measures them, raises when the refusals are not the ones it expects, and gives how many it checked, with `super(text, report)` for the uses of `examples`.
- `certify(lean, report, signatures)` says what Lean decides about one run: `lean.decide "checker", argument, ..., about: "name"` writes one theorem that the checker of the model accepts those arguments. `lean.word`, `lean.words`, `lean.string`, `lean.tag`, `lean.tags`, `lean.list`, `lean.tuple`, and `lean.record` write Ruby values as Lean terms: a word is a plain string without escapes, `lean.string` escapes quotes and backslashes for printable ASCII texts such as RBS enum types, and a tag a constructor of the model, such as `.minute`. `lean.state "statement", by: "proof term"` writes a theorem that a theorem of the model proves for values of this run, where `decide` cannot. A tag takes the name as Ruby writes it: `read_only` is `.readOnly`. `signatures` is the written RBS, so the two sides of a check come from two places: `signatures.returns("Owner", :name)` is what a method returns where it is declared once with one overload (nil for any other), `signatures.overloads("Owner", :name)` each overload as RBS prints it, both with `kind: :instance` or `:singleton` where the kind matters, and `signatures.methods`, `members`, and `aliases` give the declarations themselves. What the conformance saw is in the report as `observations` whenever `write` read it.

`examples` and `certify` are asked only for a run where the contract added signatures, so neither asks that itself. Both get the contract's report of the run as `report.json` holds it, with strings for keys: `report.fetch("kinds")`.

`write` is the one method every contract has. A new contract adds nothing to the counts that `metrics/premises.rb --check` holds.

A class that is no whole contract is refused when it loads, before any stage runs: one with no `about`, one with no `write`, one whose folder holds a `<name>_conformance.rb` that `observed_by` does not name, and one that names its own conformance when the folder holds none.

## What the gem ships

Most contracts type what one application holds, and only the pipeline reads them.
A contract can also give a type that the gem ships to every application, for one instance method of a library:

```ruby
gives "ActionController::StrongParameters#params", PARAMS,
  by: ["ActionController::StrongParameters#params"]
```

- The first argument is the instance method, as `Owner#name`. The owner is the module or class that Ruby names as the method's owner, not a class that includes it.
- The second is the RBS method type, with every class and module named from the root (`::Name`). `write` reads the same constant, so the type the pipeline writes and probes is the type the gem ships.
- `by:` names the methods of the library whose bodies the type stands on, each as `Owner#name`, as `Owner::<<self#name` for a method of `class << self`, or as `Owner.name` for one that `def self.name` defines. It is not empty, and it is narrower than the contract's markers on purpose: a change of another method the contract reads does not take this type away.

`ruby verification/contracts/shipped.rb --cache DIR` writes `lib/sigfactory/contracts.json`, the one file the gem reads (`Sigfactory::Contracts.shipped`), and `--check` exits 1 when the file differs from what the folders give. `DIR` holds the shop's locked gems (`ruby verification/dependencies/cache_shop.rb DIR`).
Each `gives` becomes one shipped contract, named `<gem>/<contract>: Owner#name`, so a premise that does not hold in an application withholds that one method.
Its premises are the `by:` methods with every body that the reviewed list holds for them, in a file the contract stands on, and its member is the def of the method in the shop's locked source, with the parameters an untyped skeleton writes.
A method that a call in a class body defines, as `delegate` does, has no def. Name that statement and the shape:

```ruby
gives "ActionController::Metal#headers", HEADERS, by: ["ActionDispatch::Response#headers", "Module#delegate", "ActiveSupport::Delegation::<<self#generate"],
  defined_by: %(delegate :headers, to: "@_response"), shape: "(*untyped, **untyped)"
```

The builder finds the statement once in the files the contract stands on and keeps its digest. The type then stands in an application only while the line Ruby names as the method's source location holds a statement with that digest, and a type of a def only while that line is a def. `shape:` is what the untyped skeleton writes for the method, since no def gives it.
The digest holds what a `delegate` statement says, and `Module#delegate` with the `Delegation.generate` it calls makes the method from it, so the builder refuses a `delegate` statement whose `by:` leaves out either; the contract stands on `lib/active_support/core_ext/module/delegation.rb` and `lib/active_support/delegation.rb` with a marker in each body.

Ruby's own reader of an instance variable, such as one that `attr_internal` makes, has no def and shares its line with every other reader of that call. Name the variable it reads:

```ruby
gives "ActionController::Metal#request", REQUEST, by: ["ActionController::Metal#initialize", "ActionController::Metal#set_request!", "ActionController::Metal#dispatch"], reads: "@_request", writers: ["set_request!", "dispatch", "request="]
```

The application answers which variable each asked method reads, from the method object: a method with no instruction sequence, no parameter, and a source location is Ruby's reader of the variable its original name names. The type stands only where the answer is that variable, and a type of any other method never stands where the answer is a reader. The type of a reader is the type of what was written to its variable, so the builder scans every Ruby file of the contract's gems in the shop's lock for writes of it (an assignment of any kind, or `instance_variable_set` with the name as a literal) and refuses a def that writes it and is not in `by:`, and a write outside a def. A write on self in a separate class does not count when the locked class declarations rule out a shared instance. The builder reads reopenings and the direct dependencies of the contract's gems too. It follows include and prepend through other modules. A module with no known host, an unknown parent or a write on another receiver still needs a review. A def of the reader's owner that calls one of those defs on self, as `dispatch` calls `set_request!`, writes what it passes, so it is a writer too and goes in `by:`. A writer that the text leaves public, such as `set_request!`, takes its value from its caller, and so does the writer that an accessor (`attr_accessor`, `attr_internal`, `attr_internal_accessor`) makes beside the reader, such as `request=`: `writers:` names each one by name, and the builder refuses a public writer it leaves out and a name that is no public writer. In an application, a file of the checked code that writes the variable the same ways, or that calls a method `writers:` names (by name, or through `send` with the name as a literal), keeps the method untyped. A method that reads the variable through such a reader, as `delegate :session, to: "@_request"` does, names the reader with `through:`, and the builder copies the reader's variable and writers onto its member, so the list of writers is worked out in one place. A write or a call with a computed name is seen by neither: the contract says so with `at_run_time ..., assumed:`.

A def that keeps its value in an instance variable, as `ActiveModel::Validations#errors` does with `@errors ||= Errors.new(self)`, names the variable with `keeps:`, and `by:` holds every def of the contract's gems that writes it. The builder refuses `keeps:` when the def's file writes no such variable. In an application, a write of the variable keeps the method untyped the same way. For every variable of `reads:`, `through:`, and `keeps:`, the builder and the gem ask one rule, `Sigfactory::Receivers.shared?` (`lib/sigfactory/receivers.rb`), whether a write by a def of one class or module can land on the object of the reader's owner. A module's def runs on its hosts. Two classes share no object when neither inherits from the other. Where the reader's owner is a module, or a class the hierarchy does not hold, a write of a class does not count only when the class and every class below it are closed and their ancestry is known and mixes in only known modules other than the reader's owner. The builder hands the rule the declarations of the contract's gems and their dependencies, and closes no class, since an app can subclass any of them. The gem hands it the booted app's classes and modules and the checked files' outlines, and closes each class that no checked file gives a superclass but Object or mixes a module into from anywhere. So a service object's own `@errors` does not count, and it counts again once a subclass of it includes `ActiveModel::Validations`. A write in a module, at the top of a file, in `class << self`, in a block of an `_eval` or `_exec` call or of `Class.new`, or on another receiver always counts in the gem. An unknown link keeps the write.

One def of a library can make a method for each value an application holds, as Devise's `define_helpers` makes `current_user` for each mapping. Name that def, the values, and the def line in its body:

```ruby
gives "Devise::Controllers::Helpers#current_%{scope}", "() -> ::%{model}?",
  by: ["Devise::Controllers::Helpers.define_helpers", "Devise.add_mapping", "Warden::Proxy#authenticate"],
  generator: "Devise::Controllers::Helpers.define_helpers", expands: "devise_mappings",
  defined_by: 'def current_#{mapping}', shape: "()", keeps: "@current_%{scope}"
```

The name, the type, and `keeps:` hold the values as `%{scope}` and `%{model}`, and the booted application fills them from what `expands:` names (`Sigfactory::Reflect::EXPANSIONS`, such as `Devise.mappings`): one member for each value, untyped where the model is no class the signatures know. The type stands only where the line Ruby names as the method's source location sits inside the generator's body, the def the reviewed list holds. `keeps:` is the variable the made method keeps its value in, and a file of the checked code that writes it keeps the method untyped. The generator's gem need not be in the shop's lock: the builder reads the generator's body from the gem's archive at each version the reviewed list names, which `ruby verification/dependencies/reviewed_archives.rb DIR` fetches into the cache with the SHA-256 that RubyGems gives, keeps it only where its digest is the one someone read, and finds `defined_by:` once in it, and a write of `keeps:` there.

A member that holds no `%{...}` and names an expansion is gated by it: the booted application answers with one empty value where the member holds, as the controller renders contract asks whether a renderer was added under a key its type takes (`plain_renderers`), and with none where it does not, and the member then stays untyped with the reason `Signatures::UNFILLED` gives. A value the reviewed bodies read at run time that only the booted application can settle is then `at_run_time ..., guarded:` rather than `assumed:`.

Each `at_run_time ..., assumed:` sentence ships with the contract, and `sigfactory assumed` prints it for an application where a member of the contract is written.

A guard is a before callback of a library that stops the request unless a reader holds a value, as Devise's `authenticate_user!` does for `current_user`:

```ruby
guards "Devise::Controllers::Helpers#authenticate_%{scope}!", reader: "current_%{scope}", test: "%{scope}_signed_in?",
  type: "() -> ::%{model}", shape: "(?untyped opts)", keeps: "@current_%{scope}",
  clears: %w[sign_in sign_out ...], calls: %w[devise_controller? warden],
  by: ["Devise::Controllers::Helpers.define_helpers", "Warden::Proxy#authenticate!", ...],
  values: ["ActionController process_action terminator"],
  generator: "Devise::Controllers::Helpers.define_helpers", expands: "devise_mappings",
  defined_by: { callback: 'def authenticate_#{mapping}!(opts = {})', reader: 'def current_#{mapping}', test: 'def #{mapping}_signed_in?' }
```

It ships as one contract of its own, `<gem>/<contract>: guard Owner#callback`, with no member. The builder finds each line of `defined_by:` once in each reviewed body of the generator, as it does for a `gives`. In an application, `Sigfactory::Guards` (`lib/sigfactory/guards.rb`) notes self as the controller and the guard's interface in each def that every way in reaches only after the callback, where the reader, the test, and each method of `calls:` are the library's, and no def on the way writes `keeps:` or calls a method of `clears:`. A callback of the application's own class guards only with a body of one statement that redirects, heads, renders, or raises unless the reader holds a value, which is why `by:` holds `performed?` and the methods that make it true.
A premise can also stand on a value that no def holds, such as the terminator lambda that stops a controller's before callbacks, which a statement inside an `included` block writes. `values:` names it by the name the gem reads it with (`Sigfactory::Definitions::VALUES`), and `Contracts::Shipped::VALUES` gives the file and the line. The builder finds that line once in the file of each version of the gem that the reviewed list names for a def of the same file, and the premise holds the digest of the lambda that starts there. The line is the claim, so it is read where it is written, as a reviewed body is. In an application, the premise holds while every class that holds the value holds a lambda from that line with that digest.

A name that a library answers in method_missing has no def and no source location, so `answers` names the method that answers it (`answered_by:`), the statement of the owner's body that makes it answer (`enabled_by:`, as `fixtures :all`), and the file that file must require for the library to be there (`required:`):

```ruby
answers "ActiveSupport::TestCase#%{accessor}", TYPE, by: BY, answered_by: "ActiveRecord::TestFixtures#method_missing",
  enabled_by: "fixtures :all", required: "rails/test_help", expands: "fixture_sets", overridden_by: %w[set_fixture_class fixture_paths= fixture_paths]
```

It ships as one contract of its own, `<gem>/<contract>: answers Owner#name`. In an application the gem declares the name, filled from `expands:`, in the skeleton of the owner where an outline of the checked code runs `enabled_by` with the literal arguments written there in the owner's body, and a file of that owner requires `required:`. With no `enabled_by:` every instance of the owner answers, as FactoryBot's definition proxy answers each name it does not define, so the gem declares the name wherever the owner has a skeleton, and `required:` is not read. It declares the name untyped, with the reason, where a premise does not hold, where the type names a class no signature declares, where the checked code calls a method of `overridden_by:`, or where `untyped:` gives the reason of a template whose values the booted app could not settle.

The builder refuses a `by:` method that the list does not hold or holds with no claim, a type that is no RBS method type or names a class not from the root, one method that two contracts give, a method with no def and no `defined_by:`, a statement that no file or two files hold, a `delegate` statement whose `by:` leaves out `Module#delegate` or `Delegation.generate`, a reader that `attr_internal` makes named by `defined_by:` (Ruby names one shared line of Active Support for each: name its variable with `reads:`), a reader that no call names once in the files the contract stands on, a writer of its variable that `by:` leaves out, a public writer (a def, a def that calls a writer on self, or an accessor's writer) that `writers:` leaves out or a name in `writers:` that is no public writer, a generator whose body no archive of the cache holds with a reviewed digest or that holds `defined_by:` other than once, a value of `values:` that the gem does not read or whose line a version of its file holds other than once, a value that `expands:` names and the application is not asked for, and a contract under `shapes/`.
It never adds a body to the list: read the body with `dependencies/method_review.rb` first.

## The conformance

A conformance is written in one form too ([`conformance.rb`](conformance.rb)). It runs in the root of a booted application and in the application's bundle, so it loads nothing of sigfactory but that file.

```ruby
require_relative "../../../conformance"

Contracts::Conformance.run("stamp_reader", database: :memory) do |check|
  check.table(:stamps) { |t| t.string :code }
  check.cases("blank" => "", "text" => "ink") do |_key, code|
    check.observing { ParcelPost::Stamp.new(code).code.empty? ? "empty" : "text" }
  end
  check.holds("a stamp keeps its code") { ParcelPost::Stamp.new("ink").code == "ink" }
end
```

- `check.cases(inputs)` runs each case that the model printed. A case is a line: the words of its key, then the words the model expects. The block gets the key and the input named for it and gives what the gems did, in the model's words. A case with no input, an input with no case, and an answer that differs each stop the run.
- `check.holds("fact") { ... }` checks one fact that the model leans on and prints no case for.
- `check.observing { ... }` runs a block where the run evidence notes each method of a gem that runs. A call of a method the contract reads belongs in one.
- `check.table` makes a table of the conformance's own and gives its name, in a database in memory (`database: :memory`) or on the Postgres server that the run names (`database: :postgres`). A conformance never reads or writes the application's data.
- `database: :postgres` is for what only a Postgres server can answer, such as what its own types cast a stored value to. The conformance says `application: false` with it. The form connects Active Record to the server that `SIGFACTORY_POSTGRES_URL` names; `check.table(:stamps)` makes `sigfactory_conformance_stamps` there, and the form drops it when the block ends. Where the run names no server or the bundle holds no pg, the conformance prints the reason as "unresolved" and runs nothing, and its contract writes nothing. Such a conformance usually runs in the target's bundle, which holds the application's pg: its contract says `observed_by ..., on: :target`.
- `application: false` is for a conformance that loads the gems it needs itself and boots no application.
- A conformance runs on the gems that the pipeline's conformances share, where the shop boots. For a gem that the shop does not hold, or one that the shop cannot boot with, the contract says `observed_by "stamp_reader_conformance", on: :target`: the conformance then runs in the target's own bundle, and boots no application.
- What only the application's own code can answer, such as the routes that its draw block gives, is observed in the application of the run. The contract says `observed_by "stamp_reader_conformance", on: :application`: the conformance then runs in the root and the bundle of the target's copy (the shop, where the run names no bundle of the target's own), and `Contracts::Conformance.run` boots it in the test environment. Such a conformance takes no `database:` and reads and writes no database. It runs on every run, because nothing keys what the application's code answers. Use it only where the gems alone cannot answer: a conformance on the shared gems or on the archives says more, since it holds for every application.
- A conformance that needs the locked gems by themselves, such as one that builds a made-up Rails application around them, runs on the archives. The contract says `observed_by "stamp_reader_conformance", on: :archives`, and the conformance says `Contracts::Conformance.run("stamp_reader", on: :archives) do |check|`. The form installs the locked archive of each gem the contract stands on, and runs the conformance's file again in a child Ruby where those gems are active at the lock's version. The block runs in the child alone and loads what it needs itself. `installed: %w[railties]` names gems that must be installed already at the lock's version (the conformance is unresolved where one is not), and `dependencies_of: %w[minitest]` names gems whose locked dependencies come from the archives too. Such a conformance has a plan, so it can hand facts to the contract with `check.saw`.

A conformance can also hand the contract facts about the gems, for a contract that writes only when the gems do what its signatures say:

```ruby
Contracts::Conformance.run("stamp_reader", plan: :required) do |check|
  check.saw(kinds: ParcelPost::Stamp::KINDS)
end
```

```ruby
def self.write(page)
  seen = page.observed(kinds: KINDS)       # { "kinds" => [...], ... }
  page.add(...)
end
```

- `plan: :required` ties the run to the files the contract stands on (`stands_on`): the block runs only when each of those files is the one the bundle loads. With other files loaded the conformance runs nothing and says why.
- `check.saw(facts)` hands over plain values that JSON holds. A conformance with no `plan: :required` may not hand facts.
- `check.sources` gives the evidence of each file in the plan, by path: what the block of `stands_on` gave beside the digest, such as the evidence of a file that is in no gem.
- `check.part?(:name)` says whether a part of the contract (`stands_on ..., part: :name`) stands on this run's lock, as the plan says. The files of a part that stands are among `check.sources`, so the block runs only when the bundle loads those files too.
- Where the cases depend on the application, the contract says `asks("config/parcels.rb") { |text| ... }` in its head: the block reads the question from the text of that file of the application, such as the names a routes file gives. The plan holds the answer of the block, the conformance finds it as `check.asked.fetch("config/parcels.rb")` and reads no file of the application itself, and `write` finds it as `page.asked`. A file the application does not have gives nil. A path with a `*` is a pattern, `asks("app/parcels/**/*.rb") { |texts| ... }`: the block gets the text of each file it matches, by path. A link that leads out of the application is not its file: one path gives nil, and a pattern stops the run. The run stops when the conformance answered another question than this run's.
- `page.observed` gives the facts in `write`. The contract stops there, with the reason in its report, when no conformance ran or when it ran on other files, and the run stops when the conformance ran on another lock than this run's.
  A keyword names a fact that the signatures are written for, with its value: `page.observed(kinds: KINDS)`. The run stops with an error when the conformance saw another value, and the error names the fact. That is an error and not a `page.stop`: the signatures would say what the gems do not do, so someone must read the gem and change the contract. Use `page.stop` where the application gives no reason to write.

## What the pipeline does with a folder

`pipeline/run.sh`, for each contract that the application's lock calls for (`list.rb` gives them):

1. With a `_conformance.rb`: `lean --run` on a model with a `main` writes `cases.txt`, `plan.rb` writes `plan.json` for a contract that stands on files (the lock's digest, the evidence of each file, and what the contract asks about the application), and the conformance runs on both in the root of the shop, in the bundle the run names (the target's own for `on: :target`), with the run evidence. A conformance `on: :application` runs in the root of the application of the run instead, in its bundle and its test environment. A conformance `on: :archives` runs in the repository's root in the verifier's bundle, with the lock and the folder of locked archives too. Its output is `observations.json`. It stops the run when the gems disagree with the model.
2. `pipeline/chain.rb` asks the contract to write at its place, and keeps `signature.rbs` (the signatures after this contract) and `report.json`.
3. `rbs validate` reads `signature.rbs`. At the one place where the signatures do not stand by themselves (`model_surface`: a skeleton of the application may name a superclass that the gem constants declare after it), the contract's folder holds a file `open` with the reason, and `application_surface.rbs`, which holds those signatures too, is validated in its place.
4. With a `certify`: `certify.rb` writes `Checks.lean` from the contract's output folder, which imports the model by its name, and prints the LEAN_PATH of the models it needs, built by `lean_build.rb`, those of the contracts the head names with `certifies_with` and then the contract's own, once a run, and Lean checks the file with them.
5. The uses of `examples` are checked with the other probes at the end.

All of it lands in `<output>/contracts/<name>/`.

`check.sh` checks every `.lean` file and runs every `*_test.rb` it finds under `verification/`, so a folder adds no line to it.

## Order

A contract reads the signatures of the stages before it. `after` names the stage it follows, or another folder contract:

| Place | What is declared there |
| --- | --- |
| `scanned` | No signature of a model yet: the models as the scan read them. See "A contract before the schema render". |
| `tests` | The test helpers alone. The model signatures are available underneath. |
| `testing` | Models and test helpers together. Contracts add notes to the checked files and declare controller methods. |
| `routed` | The checked files with those notes, ready for response contracts. |
| `model_keys`, `model_members` | The sheets of the models, inside the model query stage. See "A contract of the model queries". |
| `model_sheets` | The model queries and checked files before the pipeline writes the query signatures. |
| `model_queries` | The query signatures before the library surface. |
| `model_surface` | The skeletons and the library and model surfaces before the gem constants. |
| `with_application` | Everything the chain in `pipeline/chain.rb` writes. This is the place of a contract with no `after`. |

Two contracts at the same place run by name.
An `after` that names neither a place nor a contract stops the run before any conformance.
The order is that of every contract here, and an application runs the ones its lock gives it in that order. So a contract may name a contract of another gem: where the application does not lock that gem, the contract runs at the same place without it.

`PLACES` in [`contracts.rb`](contracts.rb) keeps a place where a stage hands on a new form. If only contracts run in between, name the preceding contract in `after`.

Between `numeric_parsers` and `application_surface` the pipeline measures the application after each stage that wrote, and after each contract that wrote at a place there. A contract at such a place needs no word for it. The measure after a contract is in `report[:measures]` under the contract's name, and only for a contract that changed the signatures or put a note in a checked file. A reader that wants the counts as they stood at some contract takes the last contract up to it that has a measure.

## A contract before the schema render

The scan ([`readers/schema.rb`](../readers/schema.rb)) reads each model's columns from the schema and its associations from its class body. Each is a reader, which the scan types or leaves with the reason, such as an option of `has_many` that it does not know. The render ([`pipeline/models.rb`](../pipeline/models.rb)) then writes one class a model with every reader that has a type.

A stage between the two types readers that the scan left. A stage that is a contract of a folder runs at a place there:

| Place | Which readers have a type there |
| --- | --- |
| `scanned` | The ones the scan typed, and the ones of the contracts at this place that run before, in the order of their `after`: typed ids, money, the SQLite and Postgres datetimes, and the association readers after them. |

`page.models` gives the models, one for each that the scan kept ([`models/portable_scanned_model.rb`](../models/portable_scanned_model.rb)). The contract uses the words of a model and of a reader:

- `model.columns`, `model.associations`, `model.column(name)`, and `model.association(name)` give the readers. `reader.type` is its type, `reader.left` the reason it has none, and `reader[:target]` a fact that the scan or a stage before holds with it. The model's class body is there as `model.statements`, `model.calls`, and `model.defs`, and an association's own call as `association.call`.
- `association.allowing(extension: "ParcelListing")` asks the scan again about the association's call, with what the scan refuses by itself allowed: the answer has the type and the keys, or the reason that is left.
- `reader.gives(type, **facts)` says what a reader gives that the scan left. The facts hold with the type, and the stages after read them by name (`reader[:extension]`). For a reader that has a type, `in_place_of:` names it, so a contract cannot take a reader that another one typed without saying so.
- `reader.stays_left(reason)` gives the contract's own reason for a reader that it read further than the scan and cannot type either.

The rules that differ from another contract are those of the model queries:

- What a contract said of a reader cannot be taken back. So `page.models` stops the contract when a file it stands on does not stand on this lock, the contract calls `page.observed` before the first `gives`, and a `page.stop` after one stops the run with an error.
- `page.add` adds what the contract declares beside the readers, such as a module that a reader's type names. It stands after the classes of the models, in the order the stages run.
- The contract's `signature.rbs` is the text after the render, and `examples` and `certify` read that text. They read no query of a model there: the model query stage runs later. A rule about what a query gives is a contract of a later place, which reads what this one noted (`page.wrote`).
- The stages after the render read the rows of the scan as before (`report[:models]`), with what the contract said.

A stage of the chain moves here as any other does ("Moving a contract here"): its contract takes the name of the place after it, and says `after` the place or the contract before it. What it declared after the render goes into `page.add`, so `portable.rbs` keeps its bytes.

## A contract of the model queries

The model query stage ([`queries/portable_model_queries.rb`](../queries/portable_model_queries.rb)) writes one set of declarations a model: its class, its relation, its collection, and more. Many rules add to the same declarations, so no rule there writes a line. Each puts what it found on the model's sheet ([`queries/portable_model_sheet.rb`](../queries/portable_model_sheet.rb)), and the stage writes the sheets at its end. [`queries/README.md`](../queries/README.md) has the steps under "How the stage writes".

A contract joins that stage at one of two places:

| Place | What stands on the sheets there |
| --- | --- |
| `model_keys` | The keys of the columns, the associations, and the enums of each model, with the type each has in `create!`, in `where`, and in `pluck`. For a contract that adds a key. |
| `model_members` | Every key, and the members of every rule that is still a method of the stage. For a contract that reads the keys and adds members. |

A contract at `model_keys` that reads the keys of another says `after` that contract.

A third place, `model_sheets`, comes after the stage wrote the sheets. The signatures there hold every interface of every model, and the place hands the checked files on. It is for a contract that writes interfaces of its own from the ones a model got, such as the relation of one association whose steps keep a module. It is a place like any other: `page.models` gives nothing there, and the contract reads the text (`page.written`) and changes it (`page.rewrite`, `page.add`).

`page.models` gives the sheets, one a model that gets a query interface. The contract uses the words of a sheet:

- `sheet.key(name, write:, where:, pluck:)` adds a key, with its type in each use. A use that is left out does not take the key.
- `sheet.member(family, text, on: [...])` adds the lines of the contract to the declarations it names (`:model`, `:relation`, `:collection`, `:chain`, `:left`). `ORDER` in the sheet's file says where the lines of each family stand in a declaration, and a new family gets its place in that list in the same change.
- `sheet.found(name: value)` says what the contract found for the model, for the rules after it. The model's class body is there as `sheet.statements`, `sheet.calls`, and `sheet.defs`, and its schema facts as `sheet.model`.

The rules that differ from another contract:

- What stands on a sheet cannot be taken off again. So `page.models` stops the contract when a file it stands on does not stand on this lock, and the contract calls `page.observed` before it puts the first key or member on a sheet. A contract that calls `page.stop` after that stops the run with an error.
- The contract's `signature.rbs` is the text after the stage wrote the sheets, and `examples` and `certify` read that text: a member on a sheet is no signature yet. The chain says so with `contracts.sheets_written(text)`, and the run stops when it does not.
- `page.add` still adds text. It stands before the declarations that the sheets give. A declaration that the members name and that must stand once after them goes in `sheet.found(after_sheets: [text])`, and the stage writes each such text once, after the sheets ([`order_columns`](gems/activerecord/order_columns/) declares `Arel.sql` so).
- `page.note` holds the report as before, and a test gives the sheets as `written(..., models: [...])`. A test of a contract before the schema render gives the scanned models the same way (`PortableScannedModel.all(rows, files, schema)`).

A rule of the stage moves into a folder once every rule that is still a method there and reads what it found has moved: the methods run between the two places, so they cannot read what a contract at `model_members` finds. [`attribute_aliases`](gems/activerecord/attribute_aliases/) is the first such contract. Its part of the stage's conformance, of the certificate writer, and of the Lean model moved with it, each into the folder.

## The saved world

A signature keeps the nil of a reader that can give nil, also where only a record from `new` gives it: the reader of a NOT NULL column is `::String?`.
That type is exact, and the checker then refuses each call on the reader's value, also in code that only meets records the database holds.
A contract does not take the nil out to make those errors go. It says what a saved record gives:

```ruby
page.when_saved("Stamp", "ink", written: "::String?", gives: "::String", because: "stamps.ink is NOT NULL")
```

`written:` is the type the stages before give the reader, and `because:` is the fact of this application that makes the sentence true, for the person who reads an error.
The contract stands on its premises as one that adds a line does, and its report holds the readers as `saved`.

At the end of the chain the pipeline writes a second text from the last signatures, [the saved world](../pipeline/saved_world.rb). It reads the class of a model as its saved record, and gives the record that may not be saved yet a type of its own:

- The class holds each reader that a contract named with the type of `gives:`. A reader is changed only where the last signatures declare it once, with no parameter, and with the type of `written:`; any other is left as it is, with the reason in the report.
- Each model with such a reader gets an interface, `_Unsaved`, that holds those readers with the type of `written:`. A class below the model takes the interface too.
- `new` of the model gives the class and the interface (`instance & ::Stamp::_Unsaved`), with the parameters of its `initialize`. The checker reads a method of such a type from the last member that has it, so the readers keep their nil there and every other method is the class's own. `new` is left as it is where the text does not settle what it takes, with the reason in the report.
- The code that can run before the row is written reads self as that type. The [unsaved callbacks](gems/activerecord/unsaved_callbacks/README.md) contract names that code where a booted copy of the application ran: each callback of the chains that run before the write, each writer that the model's own code defines, and initialize, with the methods they reach through calls on self ([unsaved_code.rb](unsaved_code.rb)). The pipeline puts a note (`# @type self: ::Stamp & ::Stamp::_Unsaved`) at the end of the line that such a def or block opens on, in the files the checker reads.

```rbs
class ::Stamp
  def ink: () -> ::String
end
interface ::Stamp::_Unsaved
  def ink: () -> ::String?
end
class ::Stamp
  def self.new: (*untyped, **untyped) -> (instance & ::Stamp::_Unsaved)
end
```

What the second text takes as true without a fact of the application is a premise, in two parts:

- An instance method that the code before the write does not reach runs on a saved record.
- A record from `new` is saved before it is handed over as the plain class. A method that takes a `::Stamp` reads its argument as saved.

The checker runs on the signatures as written, on the classes alone, and on the whole second text, and the report (`saved_world` in `portable.json`) has the errors in groups:

| Group | Which errors | What it means |
| --- | --- | --- |
| `first` | The errors of the second text | The ones to fix. `uncovered` lists those among them that the signatures as written do not show: the checker stops at the first refusal of an expression, so a nil can hide one. |
| `unsaved` | The errors of `first` that the classes alone do not give | Only the unsaved type gives them: the nil is real there. Each one in the code before the write has `through`, the names that lead to it, such as `validate > check_weight`; one with no `through` is about a record from `new`. |
| `second` | The errors of the signatures as written that the second text does not have at the same place | They pass by the premise. `missed` lists those among them that sit in the code before the write, where no note could say what self is. |

No rule of the pipeline says which error is about a nil: the runs of the checker do.

A note goes only where self is the model: on a def or a block that is written in the body of the model's own class, on a line that ends where its parameters end. The report lists the other reached code as `unnoted`, each row with the reason: code in a concern or in a class above the model, where self is every class that has the method, and code that has no line of its own, such as a one-line block. The errors of such code stay in `second`, and `missed` counts them.

The premise has holes that the checker does not see: a reader that is read after `self.ink = nil` in the same method, and a record from `new` that calls a method which nothing before the write reaches (`Stamp.new.label`). A record that `build` or `create` of an association or a relation gives is untyped in these signatures, so they say nothing of it.

The counts of every stage are those of the signatures as written, as before. `<output>/saved_world.rbs` is the second text, and `<output>/saved_world/` is the folder the checker read for it, with the notes in its files.


## What a contract changes

With `SIGFACTORY_CONTRACT_IMPACT` set, a pipeline run measures each contract on its own ([impact.rb](../pipeline/impact.rb)).
It checks the files with the signatures before the contract and after it, at the contract's place, and writes `impact.json` in the contract's folder and `impact` in `portable.json`: the lines of signatures it added, the calls it typed or lost (`untyped`), and the errors that went away or appeared (`errors`, each with its place and code).
A contract of the model queries is measured on the sheets written without it and with it, since the families after it read what it put there.
A contract that names saved readers is also measured on the `second` group of the saved world, with its readers and without them.
The measure is of the contract at its place: what a later stage adds is in neither text.
Without the variable, the run keeps no text and writes nothing more.

## Moving a contract here

A contract that moves from an area directory writes the same signatures after the move, byte for byte, on the shop and on a target. The steps:

1. Name the contract as its stage is named in the chain of `pipeline/chain.rb` (the key of its report, such as `core_ext`).
2. Say `after` the element that runs just before the stage in the chain: a place, or a contract that has moved. For a stage that is still a module, that is the place named as the stage.
3. Take the stage's lines out of `pipeline/chain.rb` and `pipeline/run.sh`. `verification/check.sh` names no test and no model, so nothing changes there. If `PLACES` has a place with the contract's name, take it out of the list and take its `contracts.stage` line out of the chain: the contract has the name now, and the contracts that follow it name it as before. A stage between `numeric_parsers` and `application_surface` has its lines together, from `was = web` to the key of its measure (`report[:with_cookies] = measured`): all of them go, with its line in `report[:probes]`, and the lines of its neighbours stay as they are. The place before it takes the measure after the contract.
4. What read `report[:<stage>]` reads `report[:contracts][:<name>]` for the contract's own report, and `report[:measures][:<name>]` for the checker's counts after it. Add no line to the chain that keeps the stage's old key: until 1.0 no old key stays for its readers. The place hands the next stage the measure after the last of its contracts that changed something, as the second value of `contracts.stage`, and the chain passes that value on, with no fallback to a key of its own.
5. Compare the `.rbs` files of two runs of the pipeline, before and after.
6. Write the index again: `ruby verification/contracts/list.rb --index > verification/contracts/INDEX.md`. When a rebase stops on that file, write it again, do not merge it by hand.

## A certificate

Follow "Say what a Lean proof holds for" in [the skill](../../.agents/skills/sigfactory-lean-verification/SKILL.md).
In short: the model proves a checker for every application, `certify` decodes the two sides of one run and compares nothing itself, the two sides come from two places, and a test runs `certify` and Lean on made-up folders where the subject is taken away ([`contract_case.rb`](contract_case.rb) builds the model once and gives a test `certified`, and `written` for what a contract writes on a made-up run; a test has no lock and no archives, so it names the evidence the run stands on as `sources:`, the parts of the contract that stand as `parts:`, and what the conformance saw on it as `seen:`, and never puts a method of its own on the contract).
A test that takes the subject away in several ways names each change and hands them to `assert_certificate`, which runs Lean on the good evidence and on each change, and holds a change to Lean's refusal (`is false`), so a certificate that fails for another reason, such as a broken import, does not count. A case that is particular to one contract, such as `certify` refusing in Ruby before Lean runs, stays written out.

## What the layout does not give yet

Ask on the ticket before you work around one of these. Each is a change to the shared files, and one session makes it.

- A Lean model that imports another contract's model. (A certificate can use the model of another contract, with `certifies_with`; a model imports only Lean's own files and the shared files below.)
- A place in the order that `PLACES` does not name. One session adds the place to `PLACES` and to `pipeline/chain.rb`.
