# Duration

Integer durations and the time they give: `2.minutes.ago`, `1.day.from_now(time)`.

## What it writes

- `Integer#minute`, `minutes`, `hour`, `hours`, `day`, and `days` give `ActiveSupport::Duration`.
- `Duration#ago`, `since`, and `from_now` with a `Time` give a `Time`, and with an `ActiveSupport::TimeWithZone` give an `ActiveSupport::TimeWithZone`.
- With no reference they give `Time | ActiveSupport::TimeWithZone`: the answer follows `Time.zone`, which the checker does not see.

Months and years stay out. They are defined on Integer too, and a calendar month is not a fixed number of seconds.

## What it stands on

- The marker lines of `stands_on` in the locked Active Support: the constructors on Numeric, `ago` and `since` on Duration, `Time.current`, and `since` on Time and on TimeWithZone.
- `duration_conformance.rb` runs on the bundle's own Active Support. It checks that each of those methods is the one of the locked file, measures the seconds of each unit, and notes the kind of time each method gives with a plain reference, with a zoned one, and with none under no zone and under a zone.
- The contract writes nothing when the conformance did not run, found other files loaded, or saw other values than the signatures say.

## Why it is right

`Duration.lean` has two checkers. `checkUnits` accepts the measured seconds only when all six units are there and each has the length of its unit. `checkOrigins` accepts only a run where a plain reference gave a plain time and a zoned one a zoned time, and where no reference gave a plain time with no zone and a zoned time under one.
`implicit_time_cannot_be_assumed_plain` shows why the result with no reference is a union: a run that gave a plain time under a zone is refused.

`certify` in `duration.rb` hands the checkers what the conformance measured.
`duration_certificate_test.rb` shows that Lean refuses a unit of another length, a unit that is gone, and a wrong kind of time.

## What it assumes

- No file of the application redefines these methods after the conformance ran. The conformance loads Active Support alone, and not the application.
