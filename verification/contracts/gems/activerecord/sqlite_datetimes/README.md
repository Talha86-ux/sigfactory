# SQLite datetimes

A datetime column of an application whose database is SQLite.

## What it says

A reader of a column that the schema declares as a datetime gives `(::Time | ::ActiveSupport::TimeWithZone | nil)`: a Time, or a TimeWithZone where the model is zone aware, or nil where nothing is stored.
It gives the column the codec too (`codec: :datetime`), which the column writers and the model queries read for what the column takes.
It declares the epoch of a TimeWithZone, `to_i`.

It runs before the schema render, after `money`.
The scan leaves such a column for its storage ("unsupported storage"), and the contract gives it the type.

The database is what `config/database.yml` names, or, where the application commits none, the one database driver that its lock holds.
The contract writes nothing where that is not SQLite, and stops where the application names none or several.
The contract for Postgres is [postgres_timestamps](../postgres_timestamps/README.md).

Its report lists the `fields` and the `type`.

## What it stands on

- `ActiveModel::Type::DateTime#cast_value` casts a string to a Time.
- `ActiveRecord::AttributeMethods::TimeZoneConversion::TimeZoneConverter#deserialize` gives a time in the zone of the process where the model is zone aware.
- `ActiveSupport::TimeWithZone#to_i` is the epoch of the time in UTC.
- `sqlite_datetimes_conformance.rb` runs the bundle's own Active Record on a table of its own, in a SQLite database in memory. It sees a model read a Time and a zone aware one a TimeWithZone, both read the epoch that was stored, and both read nil where nothing is stored and on a new record.

## Why it is right

`SqliteDatetimes.lean` models the decoding: a stored epoch reads as a plain or a zoned time with the same epoch, and nothing stored reads as nil.
The certificate states this for the epoch that the conformance stored and read back, with a zone and without one, and holds each written reader to the report.
Its examples hold a reader to its type: its epoch is an `Integer?`, and it is neither a String nor a time without nil.

## What it assumes

- Standard SQLite datetime storage.
- Ordinary Rails datetime readers and supported assignments.
- No untyped writes or custom codecs.
