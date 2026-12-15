# PerformAllLater

`ActiveJob.perform_all_later(jobs)`: many jobs handed to their adapters in one call.

## What it writes

- `ActiveJob.perform_all_later` gives `nil`. Its jobs stay `untyped`: an application with no job class of its own has no signature of `ActiveJob::Base` to name.

What each job did is on the job (`successfully_enqueued?`, `enqueue_error`), not in the value the call gives.

## What it stands on

- The marker lines of `stands_on` in the locked Active Job: the method that `EnqueueAfterTransactionCommit` prepends to `ActiveJob` when Active Record loads, and the hook that prepends it. Its body is on the reviewed list, and it ends in `nil` whatever the method behind it gives.
- `perform_all_later_conformance.rb` runs on the bundle's own Active Job, with Active Record loaded and the transaction hook included as the Rails initializer includes it, in a SQLite database in memory of its own. It checks that the call reaches the prepended method and then the locked one, and calls it with a job the adapter takes, a job the adapter refuses with an `EnqueueError`, jobs in nested arrays, and a job held until a transaction commits.
- The contract writes nothing when the conformance did not run, found other files loaded, or saw a call give another value.

## Why it is right

`PerformAllLater.lean` models the call as `nil` whatever happened to each job: taken, refused, or held for a commit. `accepts` holds what the conformance saw and the written return type to the model, and `accepted_is_the_model` says that an accepted return type is the model's for any jobs.

`certify` in `perform_all_later.rb` hands Lean what each call gave and the written return type.
`perform_all_later_certificate_test.rb` shows that Lean refuses another written return type and a run where a call gave a value.

## What it assumes

- Active Record loads, so the Rails initializer includes the transaction hook and its method answers first. The method of `active_job.rb` behind it is no premise: the check of the active definitions counts a prepended module as one that displaced it.
- No file of the application redefines `ActiveJob.perform_all_later`. The conformance loads Active Job and Active Record alone, and not the application.
- An error other than `EnqueueError` leaves the call, so the call gives no value then.
