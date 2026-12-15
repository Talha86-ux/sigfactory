# Postgres timestamps

A timestamp column of an application whose database is Postgres.

## What it says

A reader of a column that the schema declares as a datetime gives `(::Time | ::ActiveSupport::TimeWithZone | ::Float | nil)`.
Postgres keeps `infinity` and `-infinity` in a timestamp column, and its type casts them to `Float::INFINITY` and `-Float::INFINITY` before Rails sees a time.
A finite value reads as in [sqlite_datetimes](../sqlite_datetimes/README.md): a Time, or a TimeWithZone where the model is zone aware, or nil.
It gives the column the codec too (`codec: :datetime`), and declares the epoch of a TimeWithZone, `to_i`.

It runs before the schema render, after `sqlite_datetimes`, which reads the database of the application the same way.
It writes nothing where that is not Postgres.

Its report lists the `fields` and the `type`.

## What it stands on

- `ActiveRecord::ConnectionAdapters::PostgreSQL::OID::DateTime#cast_value` casts `infinity` and `-infinity` to a Float, and anything else as `ActiveModel::Type::DateTime#cast_value` does.
- The same methods as [sqlite_datetimes](../sqlite_datetimes/README.md) for a finite time.
- `postgres_timestamps_conformance.rb` runs the target's own Active Record (`observed_by ..., on: :target`) on a table of its own on the Postgres server that the run names (`SIGFACTORY_POSTGRES_URL`), and drops it. It sees what the SQLite conformance sees, and both infinities read as a Float. Where the run names no server, or the target has no pg, it runs nothing, and the columns stay untyped.

## Why it is right

`PostgresTimestamps.lean` models the decoding: a finite timestamp reads as any datetime column does, and each infinity reads as a Float.
The finite decoding is a copy of the one in `SqliteDatetimes.lean`, because a folder model imports no file outside its folder.
The certificate states these for the epoch that the conformance stored and read back, and holds each written reader to the report.

## What it assumes

- Standard Postgres timestamp storage.
- Ordinary Rails datetime readers and supported assignments.
- No untyped writes or custom codecs.
