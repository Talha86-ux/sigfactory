# Record persistence

What a record of a model gives from the methods that write its attributes or its row: `order.update(paid: true)`, `order.update!(paid: true)`, `order.assign_attributes(paid: true)`, `order.update_column(:paid, true)`, `order.increment!(:count)`, `order.toggle!(:paid)`.

## What the gem ships

The results are the ones the gem ships (`gives`), for the record of each model. The arguments are the registry entry of the same name (`registry:`), which the gem builds from the model's writers or columns, so a misspelled column is still refused:

- `update`, `update_columns`, `update_column`, and `toggle!` give a bool.
- `update!` gives true, or raises.
- `assign_attributes` gives nothing to use.
- `increment`, `decrement`, `toggle`, `increment!`, and `decrement!` give the record.

The registry entry must give the result the contract holds. Where it does not, or where a premise does not hold, or the app holds another method under the name, the method is untyped, with the reason that `sigfactory untyped` lists.

The pipeline writes nothing for these methods, so this contract writes nothing there.

## What it stands on

- The marker lines of `stands_on` in the locked Active Record and Active Model: each method, and the defs it reaches on the way to the row: `save` and `save!` of `Transactions`, `Validations`, and `Persistence`, `create_or_update` of `Callbacks` and `Persistence`, `with_transaction_returning_status`, `update_attribute`, and Active Model's `assign_attributes`.
- `record_persistence_conformance.rb` runs on the booted application. On a table of its own in memory, it runs each method, with a failed validation for `update`, `update!`, and `toggle!`, and with a row that is gone for `update_columns` and `update_column`. It also checks which def answers each name on the record.

## What it assumes

- A record answers these methods with Active Record's own defs. The gem withholds the type where the app holds another.
- The record's `save` and `save!` are Active Record's own. An app that redefines `save` to give another value is not checked; `sigfactory assumed` lists this.

The contract has no Lean model: the results are bool, true, and the record, which the conformance sees on each method.
