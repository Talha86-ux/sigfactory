# Known counterexamples

Each file here sets `CASES`, a list of soundness probes in the form `bin/probe` reads: `[name, source, expression]`, `[name, source, expression, target]`, or `[name, source, expression, owner, method]`.
The source is a small plain project, the expression runs after it is loaded, and the type sigfactory writes for the target must hold the value the expression returns.
The head of `bin/probe` has the full form.

CI's probes job runs every case on the change and on its base, and fails only where a HOLE or an error is new.
A case that main still fails stays here: it records a hole that is known, and a change that closes it shows as gone in the job's output.

A new counterexample is a new case, in an existing file of its kind or in a new `*cases*.rb` file under a folder named after the kind.
Write invented code only, in English.
Run it before you hand it on:

```bash
bundle exec bin/probe --base main test/probes/KIND/cases.rb
```
