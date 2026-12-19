# Integer keys

A String as the value of a model's integer primary key: `Parcel.where(id: params[:id])`, `Parcel.find_by(id: "12")`, `Parcel.find("12")`.

## What it says

Where a model has the implicit id column and its class body does not set the primary key, the id takes a String where it takes an Integer.
Active Record hands the value to the key's type, whose `serialize` reads a numeric String as its `to_i` and any other String as no value.
So a String finds the record an Integer finds, or no row, and the result has the same type: `find` gives the record or raises `RecordNotFound`, `find_by` gives the record or nil, and `where` gives the relation.

The contract writes no signature itself.
It says on each such model's sheet that the key takes `::String` (`key_strings`), and the [where conditions](../query_conditions/) add `::String | ::Array[::String]` to the id key of `query_attributes`.
A model whose id another contract typed, such as a [typed id](../typed_ids/), keeps that type.

It leaves out:

- a key of another type, a primary key the class body sets, and a model with no id.
- a list that mixes Integers and Strings. Active Record reads it too, but the key takes a list of one or of the other.
- `find` itself. The pipeline writes no type for a model's `find`; the gem's model signatures do, and they stand on the same lines.

Its report, `models`, lists each model and whether its key takes a String.

## What it stands on

- `ActiveModel::Type::Integer#serialize`: a numeric String is its `to_i`, any other String is nil, and a value out of the type's range raises RangeError.
- The model's `find` with one id runs `cached_find_by` on the primary key, whose cached statement binds the id through the key's type (`StatementCache::BindMap#bind`, `QueryAttribute#with_cast_value` and `#value_for_database`, `Attribute#_value_for_database`), and gives no records when binding raises RangeError (`StatementCache#execute`).
- A relation's `find` (`FinderMethods#find`, `#find_with_ids`, `#find_one`) is a where on the primary key, which binds the value with the column's type (`PredicateBuilder#build_bind_attribute`, `BasicObjectHandler#call`). Several ids are a where with the list (`#find_some`, `#find_some_ordered`), whose IN list serializes each value with the column's type and leaves out the ones that give nil (`Arel::Nodes::HomogeneousIn#casted_values`), and the records are ordered by the ids cast with the key's type (`#cast_primary_key`).
- A collection's `find` is its association's, which is the scope's find, or, for a loaded association with `inverse_of`, a scan that compares the `to_s` of each id (`CollectionProxy#find`, `CollectionAssociation#find`, `#find_by_scan`).
- `integer_keys_conformance.rb` runs in the bundle the conformances share, on tables of its own in memory with the implicit id. It finds records by numeric Strings on the model, a relation, a collection loaded and not, with several ids and a list, with find_by, and with where. It sees that a String that is no number, and one out of the key's range, find no row: find raises RecordNotFound, find_by gives nil, and where gives no records. It hands over what held, and the contract writes only when all of it did.

## What it assumes

- A model with the implicit id column keeps id as its primary key, of the integer type, outside its class body too.
- The adapter's type of the id column serializes as Active Model's integer type. SQLite's, Postgres', and MySQL's integer types inherit its `serialize`.

## What Lean proves

`IntegerKeys.lean` models the bodies the arm stands on: every way to the query binds the id with the key's type, whose `serialize` gives no value for a String that is not numeric and else its `to_i`, and a value out of the key's range finds no row.

- `text_of_an_id_finds_the_same` and `several_texts_find_the_same`: for every app, the text of an id finds what the id finds, one or several, where the text of an Integer is numeric and reads back as it, as Ruby's `to_s` and `to_i` give.
- `non_numeric_finds_none` and `out_of_range_finds_none`: any other String finds no row, so the result is the record an Integer gives, or none.
- `agrees_sound`: the checker that `certify` asks about one run holds what the conformance saw on each way to the query to the model.

What the contract writes is one more arm of a key that the where conditions certify.
