# Fixture readers

What a test reads of its fixtures: `users(:aki)`, `users(:aki, :bo)`, `users`.

## What it writes

- For each fixture set that `fixtures :all` names, the test class gets a reader named after the set, with a `/` of a folder turned into `_`.
- With one name of a fixture of the set, as a Symbol or a String, and an optional `:reload` or `true`, the reader gives a record of the set's model.
- With two or more names, it gives an Array of those records. With none, or with `:reload` or `true` alone, it gives an Array of every record of the set.
- A name in a variable can be `:reload`, which gives the Array, so a call with any other argument, as a name in a variable or a name that is no fixture of the set, takes the last overload, which is untyped.

## What the gem ships

The type is the one the gem ships (`answers`), as a template of the expansion `fixture_sets`. No def holds a reader: `TestFixtures#method_missing` answers each name that is a key of the class attribute `fixture_sets`. So the gem declares the readers in the skeleton of `ActiveSupport::TestCase`, and only where the app's checked code runs `fixtures :all` in the body of that class, in a file that requires `rails/test_help`.

Reflect fills a row for each file under `test/fixtures` but `files/`, from the text of the file, without running it or its ERB.
The names are the keys at the start of a line. A line that is one ERB tag that writes nothing makes no key.
A file whose text does not settle its names (ERB that can write a key, a `_fixture` key, a key no test can name, a key YAML reads as no String, such as `yes`), a set with no model of its name, and a set with a folder of the same name get a reader that stays untyped, with the reason.
The readers stay untyped when the app's checked code calls `set_fixture_class` or sets `fixture_paths`.

## What it stands on

- The marker lines of `stands_on` in the locked Active Record: `fixtures :all` names each set by its file under the fixture paths and puts it in `fixture_sets`; `method_missing` answers those names through `access_fixture`, which takes a last `:reload` or `true` away, gives one record for one name and an Array otherwise, and reads every name of the set for none; `Fixture#find` finds the record with `find_by!`; and the model of a set with no `_fixture` is its name, singular where the tables are plural, when that is a model.
- `fixture_readers_conformance.rb` runs in the shop. It makes a table of its own in memory, a model over it, and a fixture file in a folder it removes, builds a test class with `fixtures :all`, and notes what the reader gave with one name, with one name and `:reload`, with two names, with none, and with `:reload` alone. It sees that `fixtures :all` names the set by its file and that no def holds the reader. The contract writes only when the answers are the ones in `SEEN`.

## What it assumes

- Requiring `rails/test_help` includes `ActiveRecord::TestFixtures` in `ActiveSupport::TestCase` and starts its fixture paths with `test/fixtures`.
- The fixtures a test reads are the ones the fixture files name.
- No code of the app defines `method_missing` on a test class ahead of `TestFixtures`.

## What Lean proves

`FixtureReaders.lean` models `access_fixture`: it pops a last `:reload` or `true`, notes whether exactly one name is left, takes every fixture's name when none is, and maps each name to its record, raising for a name the set lacks; it gives the one record when one name was left, else the Array.

- `one_name_gives_its_record`: for every app, one name, with or without `:reload`, gives that record.
- `no_name_gives_every_record`: no name, or `:reload` alone, gives an Array of every fixture's record.
- `several_names_give_an_array`: two names or more give an Array of their records.
- `a_missing_name_raises`: a name the set lacks raises.
- `agrees_sound`: the checker that `certify` asks about one run holds what each call of the conformance's reader gave to the model.

These are the overloads the contract writes; a name in a variable may be `:reload`, which is why such a call gets the last, untyped overload.
