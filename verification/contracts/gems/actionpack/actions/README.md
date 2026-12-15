# Actions

The instance variable that a controller's `before_action` sets from a finder, as each action sees it.

## What it writes

No signature. For a controller under an `ApplicationController` that comes straight from `ActionController::Base`, whose class body holds one `before_action :name` with no option or one literal `only:` or `except:`, and a private method of that name that sets one instance variable from `find_by` or `find_by!` on a model, it puts a note for the checker at the end of each public action's `def` line in a copy of the checked file: `# @type ivar @record: ::Model`, with `?` where the callback does not run for the action or the finder may give nil.

The stages after it check the copy with the notes. Its report, `controllers`, lists each controller it read, with the callback, the finder, and each action's note.

A controller with any other filter, a skip, a second write of the variable, or a method with parameters gets no note.

## What it stands on

- The marker lines of Action Pack's `process_action` callbacks in `abstract_controller/callbacks.rb`: the callback chain and its terminator, the `only` and `except` options, and the run of the chain around the action.
- `actions_conformance.rb` runs in the bundle the conformances share, with a table of its own in memory. It dispatches each case of `Actions.lean` through a controller with the callback: each selector, a hit and a miss with and without a bang, and a callback that renders or not.
- The contract stops when a marker line does not stand, and the files keep no note.

## Why it is right

`Actions.lean` models the dispatch of a fresh controller with one callback. `required_iff` proves that every reachable entry has a record exactly when the callback applies to the action and the finder raises on a miss. `certify` states, for each note, that the callback applies to the action as the report says and that the record is required exactly when the note has no `?`, and Lean decides it.

`examples` shows that a note that may be nil is refused as the model alone. The chain also puts a use of the variable into each annotated action of a copy of the files and checks that the checker reads the note's type there (`probe`, which gets the checked files with the notes).

## What it assumes

- Fresh Rails dispatch, no direct action calls.
- No overrides, inherited or dynamic writes, or filter changes.
- Standard finder and callback semantics.
