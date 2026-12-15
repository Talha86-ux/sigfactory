# Flow

Single-key finders and literal fixture access in tests: `find_by` gives the model or nil, `find_by!` and a fixture label the model, and a setup that assigns one of them once types its instance variable.

## What it writes

- Inside each model's class, the members the stages before declared: the direct returns that [`readers/direct_returns.rb`](../../../../readers/direct_returns.rb) reads from the model's own methods, `reload` returning `self` (unless a column blocks the name), and `self.find_by` and `self.find_by!` with one overload per typed column, `find_by` returning the model or nil.
- Inside `_Rows` of a model that a direct collection reaches: `reject` with a block, and `find_by` and `find_by!` the same way. `select` is the [selected columns](../selected_columns/README.md) contract's.
- Where the test helper declares `fixtures :all` on `ActiveSupport::TestCase` (nested in `module ActiveSupport` or not), an accessor on `ActiveSupport::TestCase` for each fixture file under `test/fixtures`: one label (a label of the set, or any String) gives the record, none gives every record, and two or more give theirs in order. A file of a model's table gives the model; any other file, named by its path with `/` as `_`, gives `untyped`.
- In each test class with one `setup` block, the instance variables that the block assigns once, from a fixture label or a single-key `find_by` or `find_by!`, with the type of that call. A setup with a conditional, a `next`, `break`, or `return`, or a second write of the variable gives none.
- A model that defines its own `self.find_by` or `self.find_by!` ends the run.

## What it stands on

- The marker lines of `stands_on` in the locked Active Record: the fixture accessor returns one record for one name, every record for none, and a list otherwise; `reload` replaces the attributes with a fresh read; `find_by` and `find_by!` on a class and on a relation take the first match, and `find_by!` raises where there is none.
- The labels of each fixture file, read from its YAML syntax alone (`asks`). It evaluates no ERB, tag, or helper. A fixture file that is a link out of the application stops the run.

The conformance checks class and relation finders, reload and fixture labels on two records in memory.

## Why it is right

[`Flow.lean`](Flow.lean) separates a nil result from a missing row that raises (`run`, `nullable`), and gives the three arms of a fixture accessor (`access`). `certify` decodes each written `find_by` and `find_by!` of a model, and of its `_Rows` where it has them, and Lean checks (`findersWritten`) that each overload takes one typed column, that every typed column of the report has one, and that each gives the model, with nil exactly for `find_by`. It decodes each accessor of a model's fixture set, and Lean checks (`accessorWritten`) that it has the three arms of `access`, with the set's labels and any String.

`examples` reads each typed instance variable in a class that inherits the test class, and calls each model's `find_by!` and `find_by` with its first typed column: the checker must take `find_by!` as the model and refuse `find_by` as the model.

## What it assumes

- Rails' standard finders and fixture naming.
- Inline ERB values keep the YAML's structure.
- The test body follows a successful setup, with no write in between.
