# Record finders

What a model, its relation, or its collection gives from `first`, `last`, and `take`: `Order.first`, `customer.orders.last`, `Order.where(paid: true).take(3)`.

## What the gem ships

The types are the ones the gem ships (`gives`), for the relation class, the association relation class, and the collection class that Active Record makes for each model, and for the model's own object:

- `first!`, `last!` and `take!` take no arguments. They call the matching finder and raise `ActiveRecord::RecordNotFound` when it gives nil. Even on a collection, the raising method comes from `FinderMethods`.
- Without a count, each gives one record of the model, or nil when no row is found.
- With a count, each gives an Array of the model's records, empty when no row is found, never a relation.

The relation answers each of them with the def of `ActiveRecord::FinderMethods`. The collection answers `first` with the same def, and `last` and `take` with defs of `ActiveRecord::Associations::CollectionProxy`, which may load the collection and then call the relation's def. The model's own object hands the call to `all` with the delegate line of `ActiveRecord::Querying`.
A query through a collection, as `customer.orders.where(paid: true)`, is the model's association relation, which answers each of them with the def of `ActiveRecord::FinderMethods` too. It loads its records with an `exec_queries` of its own, which gives what the relation's gives after it sets each record's inverse and strict loading.

Where a premise does not hold, or the app holds another method under the name, the method is untyped, with the reason that `sigfactory untyped` lists. The query methods that sigfactory writes from its own registry do not write it there, because that type stands on the same bodies.

The pipeline types `first` on its own sheets through the query conditions contract, so this contract writes nothing there.

## What it stands on

- The marker lines of `stands_on` in the locked Active Record: `first`, `last`, `take`, and the private methods they call (`find_nth`, `find_nth_with_limit`, `find_last`, `find_take`, `find_take_with_limit`), the relation's `records`, the association relation's `exec_queries`, and the collection's `last`, `take`, and `find_nth_with_limit`. Its delegate line in `querying.rb` is held by its digest, with the two methods of Active Support that make a method from a `delegate` line.
- `record_finders_conformance.rb` runs on the booted application. On tables of its own, it runs each finder with and without a count on a relation, a loaded relation, a relation with a limit, a collection, a loaded collection, and the model's class, on rows and on none. It also checks which def answers each name on each of them.

## What it assumes

- A model's relation class, its collection class, and its own object answer `first`, `last`, and `take` with Active Record's own defs. The gem withholds the type where the app holds another.

## What Lean proves

`RecordFinders.lean` models the finders on the rows a relation loads: without a count `first` and `take` give the first row or nil and `last` the last, with a count each gives an Array of rows, and a form ending in ! gives the plain form's record or raises.

- `one_is_a_row_or_nil` and `one_on_no_rows_is_nil`: for every app, a finder without a count gives one of the loaded rows, or nil on no rows.
- `many_are_rows`: with a count it gives an Array of loaded rows, never nil.
- `bang_is_a_row`: a form ending in ! gives a loaded row or raises.
- `agrees_sound`: the checker that `certify` asks about holds the type the gem ships for each finder on each receiver to those shapes.

Each loaded row is an instance of the model, which the conformance sees on each receiver.
