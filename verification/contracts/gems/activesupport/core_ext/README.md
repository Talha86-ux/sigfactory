# Core extensions

The Active Support methods that are mixed into core classes: `value.blank?`, `"<b>".html_safe`, `names.to_sentence`, `time.beginning_of_day`.

## What it writes

- `Object#blank?` and `present?` give `bool`, and so do the same methods of `ActiveSupport::TimeWithZone` and `ActiveRecord::Base`. Each query interface that the stages before declared gets `blank?` and `present?` too: an interface stands for a relation, and a relation is not an Object in RBS.
- `String#html_safe` gives `ActiveSupport::SafeBuffer`, declared as a `String`.
- `Array#to_sentence` with no argument or a hash gives a `String`.
- `Time.zone` stays `untyped`: the reader gives whatever `zone_default` holds, and that accessor is open.
- `String#pluralize` gives a `String`. The count and the locale stay open.
- `Module#delegate` gives the `Symbol`s it defined.
- `beginning_of_day` and `change` of a `Time` give a `Time`, and of a `TimeWithZone` a `TimeWithZone`.
- `<`, `<=`, `>`, and `>=` of a `TimeWithZone` take a `Time` or a `TimeWithZone` and give `bool`.
- Of a `TimeWithZone`, `httpdate` gives a `String`, `strftime` of a `String` a `String`, `month` and `day` an `Integer`, `monday?` a `bool`, and `between?` of two times a `bool`. Each hands the call to its UTC or its local `Time`, or through `method_missing`, which gives back a value that is no time as it is.
- A `Time` or a `TimeWithZone` minus a `TimeWithZone` gives a `Float`. Of `Time#-` the contract adds only that overload in front of Ruby's own.
- A `Time` compared with a `TimeWithZone` by `<`, `<=`, `>`, or `>=` gives `bool`. Comparable answers them through `Time#<=>`, whose wrapper compares with the UTC time of a `TimeWithZone`. The contract adds only that overload in front of Ruby's own.

A method that the signatures already declare keeps its declaration.

## What it stands on

- The marker lines of `stands_on` in the locked Active Support.
- Two things that no marker can name, read from the locked files on each run. `month` and `day` are defined by a string eval in a loop; the contract types each name of that loop whose body calls the same name on the local time. `Time#-` is the last of two wrappers, and the contract reads from the order of the aliases that it runs `minus_with_coercion`, then `minus_with_duration`, then Ruby's own. In the same way it reads that `Time#<=>` runs `compare_with_coercion`, then Ruby's own.
- `core_ext_conformance.rb` runs on the bundle's own Active Support. It notes what `blank?` gives for eleven kinds of value and the class that each other method gives, and checks that `present?` is the negation of `blank?` and that each method refuses an argument that the signatures do not take.
- The contract writes nothing when the conformance did not run or found other files loaded, and stops the run when it saw other values than the signatures say.

## Why it is right

`CoreExt.lean` has the checker `checkTable`: it accepts a table of values and what `blank?` gave only when each row is what the model says. `present_negates` shows that `present?` follows from `blank?`.
The model also shows why a `blank?` guard does not make a Postgres datetime one type: the guard drops nil and keeps the float that infinity becomes (`guard_keeps_float`).

`certify` in `core_ext.rb` hands the checker what the conformance saw.
`core_ext_certificate_test.rb` shows that Lean refuses a table with a row that differs from the model.

## What it assumes

- No file of the application redefines these methods after the conformance ran. The conformance loads Active Support alone, and not the application.
