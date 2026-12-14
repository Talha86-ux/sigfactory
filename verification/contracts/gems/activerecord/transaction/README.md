# Transaction

Active Record transactions: `Parcel.transaction { ... }`, `parcel.transaction(requires_new: true) { |handle| ... }`, and the handle the block gets.

## What it writes

- `transaction` on a model class and on a record takes `requires_new:` and `joinable:`, needs a block, and gives the block's value or `nil`.
- The handle's `open?` gives a `bool`.
- The handle's `closed?` gives `nil` while it is open, `true` for the null transaction, or a state symbol: the values the locked bodies can return.

Isolation options and other database adapters are outside the contract.

## What it stands on

- The marker lines of `stands_on` in the locked Active Record: the forwarding from the class and the record, the adapter's `transaction`, the transaction manager, and the handle.
- The values `closed?` returns are read from the locked bodies: the handle's `closed?` is true with no internal transaction and the internal transaction's `closed?` otherwise, that one is its state's `finalized?`, which is the state itself, and the states are the values `TransactionState` writes to `@state`. A body of another shape, or a state the Lean model does not name, and the contract does not stand on this lock.
- `transaction_conformance.rb` runs on the bundle's own Active Record, in a SQLite database in memory of its own. It checks that each method is the one of the locked file, runs a commit, a `false` result, a rollback, an exception, and a joined and a savepoint rollback, and notes what each handle answers before and after it closed.
- The contract writes nothing when the conformance did not run, found other files loaded, or saw other values than the model says.

## Why it is right

`Transaction.lean` gives each case its outcome: a normal result such as `false` commits the write, `ActiveRecord::Rollback` gives `nil` in a joined and in a savepoint transaction, and a joined rollback can leave the write for the enclosing transaction to commit. `checkCase` accepts a case that returned its outcome.
`checkHandles` accepts handles whose `closed?` is a value the written RBS names, and that are open only while `closed?` is `nil`. `boolean_only_loses_committed_state` shows why `closed?` is no `bool`.

`certify` in `transaction.rb` hands Lean what the conformance saw, and the states decoded from the written RBS.
`transaction_certificate_test.rb` shows that Lean refuses a case with another outcome, a state the RBS leaves out, and a handle that is open after it closed.

## What it assumes

- No file of the application redefines these methods after the conformance ran. The conformance loads Active Record alone, and not the application.
