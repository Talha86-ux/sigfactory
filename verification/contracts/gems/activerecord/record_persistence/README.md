# Record persistence

What a record of a model gives from the methods that write its attributes or its row: `order.save`, `order.update(paid: true)`, `order.update!(paid: true)`, `order.assign_attributes(paid: true)`, `order.update_column(:paid, true)`, `order.increment!(:count)`, `order.toggle!(:paid)`.

## What the gem ships

The results are the ones the gem ships (`gives`), for the record of each model. The arguments are the registry entry of the same name (`registry:`), which the gem builds from the model's writers or columns, so a misspelled column is still refused:

- `save`, `update`, and `toggle!` give a bool, or nil where a callback raises `ActiveRecord::Rollback`: the transaction of the save takes the raise.
- `update_columns` and `update_column` give a bool. They run no callback.
- `save!` and `update!` give true, nil where a callback raises `ActiveRecord::Rollback`, or raise.
- `assign_attributes` gives nothing to use.
- `increment`, `decrement`, `toggle`, `increment!`, and `decrement!` give the record.
- `destroy!` gives the record, or true where the record's own destroy callbacks call it again, and raises where a callback halts or raises `ActiveRecord::Rollback`. It takes no argument.

`save`, `save!`, and `destroy!` have no registry entry: they take the options of a save, untyped, and a block. The registry entry of the others must give the result the contract holds. Where it does not, or where a premise does not hold, or the app holds another method under the name, the method is untyped, with the reason that `sigfactory untyped` lists. `update`, `update!`, and `toggle!` give what `save` or `save!` gives, so where `save` or `save!` is untyped, they are untyped too: an app or a gem that defines `save` on a model takes their types away.

The pipeline writes nothing for these methods, so this contract writes nothing there.

## What it stands on

- The marker lines of `stands_on` in the locked Active Record and Active Model: each method, and the defs it reaches on the way to the row: `save` and `save!` of `Suppressor`, `Transactions`, `Validations`, and `Persistence`, `create_or_update` of `Callbacks` and `Persistence`, `with_transaction_returning_status`, `update_attribute`, Active Model's `assign_attributes`, and `destroy` of `Transactions`, `Callbacks`, and `Persistence` with the record's `freeze`.
- `record_persistence_conformance.rb` runs on the booted application. On a table of its own in memory, it runs each method, with a failed validation for `save`, `save!`, `update`, `update!`, and `toggle!`, with a suppressed class for `save` and `save!`, with an `after_update` callback that raises `ActiveRecord::Rollback` for `save`, `save!`, `update`, `update!`, and `toggle!`, with a row that is gone for `update_columns` and `update_column`, and for `destroy!` with a `before_destroy` that halts, an `after_destroy` that raises `ActiveRecord::Rollback`, and a `before_destroy` that calls it again. It also checks which def answers each name on the record, and that `save` and `save!` run `Suppressor`, `Transactions`, `Validations`, and `Persistence` in that order.

## What it assumes

- A record answers these methods with Active Record's own defs. The gem withholds the type where the app holds another.

## What Lean proves

`RecordPersistence.lean` models the bodies the results stand on: `save` through Suppressor, the transaction that gives nil on ActiveRecord::Rollback, the validations, and `create_or_update`; `save!` with a raise in place of false; `update`, `update!`, and `toggle!` through them; and `destroy!` over what `destroy` gives.

- `save_is_bool_or_nil`: for every app, `save`, `update`, and `toggle!` return a bool or nil for every outcome of a save, and raise for none of them.
- `save_bang_is_true_or_nil`: `save!` and `update!` give true or nil, or raise.
- `destroy_bang_is_record_or_true`: `destroy!` gives the record it froze, or true while the record's own destroy callbacks run, or raises.
- `agrees_sound`: the checker that `certify` asks about holds the result each shipped type writes to the result the model gives, for all fourteen methods.

The counters and `toggle` end in `self`, and `update_columns` in `affected_rows == 1`, which the model takes as written.
