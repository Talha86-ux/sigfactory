# Money

A column of cents that the application's own codec `Money` reads.

## What it says

A model that says `attribute :amount, Money::Type.new` on an integer column reads that column as `::Money?`.
The column takes a Money or a number of cents as input (`input_type`), which the model queries read for `create!` and `where`.
The column carries the codec (`codec: :money`), and the model queries type `sum`, `minimum`, and `maximum` of it: `sum` gives `(::Money | 0)`, and `minimum` and `maximum` give `::Money?`.

The contract declares the codec.
It also declares `attribute` on `ActiveRecord::Base`, which the typed ids read too: whichever of the two writes first writes it.

It runs before the schema render, after `typed_ids`.
The scan leaves a column that the class body reads with `attribute` ("explicit model definition"), and the contract gives it the Money.

It leaves out:

- a column that the class body names in another call too (`enum`, `serialize`, `store`, ...), or whose reader or writer it defines;
- a column that is not an integer;
- an application whose `app/models/money.rb` is not the codec its conformance ran, or that declares `Money` in another file too.

Its report lists the `fields`.

## What it stands on

- `ActiveModel::AttributeRegistration::ClassMethods#attribute` registers the type that the class body gives, and resolves a Symbol to a registered type.
- `ActiveRecord::Calculations#sum` with a column name is `calculate(:sum, column)`. `#calculate` gives 0 for the sum of a none relation and nil for its minimum and maximum, with no query. `#execute_simple_calculation` casts the one value of an ungrouped result with `#type_cast_calculated_value`, which decodes a sum with 0 in place of a missing value, and a minimum or maximum as it is.
- `money_conformance.rb` runs the application's codec in the bundle the conformances share, on tables of its own in memory. It sees the codec cast a Money or a number and refuse a string, a sum over rows and over no rows give a Money, a none relation sum to the Integer 0, and a minimum or maximum over no rows give nil. It hands over what it saw and the digest of the codec it ran, and the contract writes only when that is the digest of the application's `app/models/money.rb`.

## Why it is right

`Money.lean` models the sum of an ungrouped calculation and of a none relation, the extremes over no rows, and addition of cents.
The certificate states these for the values that the conformance saw, and holds each written reader to the report.
The queries that take and give a Money are probed at the end of the model queries ([`money_queries.rb`](../../../../queries/money_queries.rb)), which this contract runs too early to see.

## What it assumes

- The money codec source matches the checked implementation.
- Integer payloads of cents.
- Standard ungrouped calculations and attribute dispatch.
