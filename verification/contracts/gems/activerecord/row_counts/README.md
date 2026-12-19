# Row counts

What `update_all` and `delete_all` give: `Order.where(paid: false).update_all(paid: true)`, `customer.orders.update_all(note: nil)`, `Order.delete_all`.

## What the gem ships

The types are the ones the gem ships (`gives`), for the relation class and the collection class that Active Record makes for each model, and for the model's own object:

- `update_all` on a relation, a collection, and the model takes one argument and gives an Integer.
- `delete_all` on a relation and on the model takes none and gives an Integer.

A relation made with `none` gives 0 without a statement. Any other gives what the connection's `update` or `delete` gives, which is the adapter's count of the rows the statement changed. The count is the adapter's, so the types are filled only with the models of an app where every database configuration of every environment, and every model's own configuration, names SQLite3's adapter class itself, and that class answers each method on the way with Active Record's own def (`sqlite_models`). Elsewhere they stay untyped.

A collection's `delete_all` is its own method: it gives the records it removed or a count, by the association's `dependent` option. The gem gives it nothing.

Where a premise does not hold, or the app holds another method under the name, the method is untyped, with the reason that `sigfactory untyped` lists.

## What it stands on

- The marker lines of `stands_on` in the locked Active Record: the relation's `update_all` and `delete_all`; the model's and the pool's `with_connection`; the methods the query cache writes on the abstract adapter, which call super; `update`, `delete`, `exec_update`, `exec_delete`, `internal_execute`, and `raw_execute` of `DatabaseStatements`; the adapter's `log` and `with_raw_connection`; SQLite3's `perform_query` and `affected_rows`; and `Result.empty` and `Result#initialize`. `internal_execute` passes no `batch:`, so `perform_query` takes the path that sets the count: `raw_connection.changes` where `total_changes` moved, and 0 otherwise. Active Support's `instrument` gives its block's value.
- The delegate line of `querying.rb` is held by its digest, with the two methods of Active Support that make a method from a `delegate` line.
- `row_counts_conformance.rb` runs on the booted application, on tables of its own in memory. It runs `update_all` and `delete_all` on a relation, a relation made with `none`, a collection, and the model, on rows and on none, with prepared statements and without, and compares each count with the one the contract is written for. It also checks which def answers each name on each receiver and on the connection.

## What it assumes

- The sqlite3 gem's `SQLite3::Database#changes` gives an Integer: its C code returns `INT2NUM(sqlite3_changes(...))`. The conformance sees it.
- A model's relation class, its collection class, and its own object answer `update_all` and `delete_all` with Active Record's own defs. The gem withholds the type where the app holds another.

The contract has no Lean model: the type it gives is one class, which the conformance sees on each receiver and each path of `perform_query`.
