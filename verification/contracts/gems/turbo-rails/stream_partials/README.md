# Stream partials

Where a partial runs when a Turbo stream renders it: `turbo_stream.replace :total, partial: "orders/total"` in a template, and the other actions of the same list.

## What it gives

- `turbo_stream` makes a tag builder with the view it is called in. Each action (`replace`, `update`, `append`, `prepend`, `before`, `after`, and their `_all` forms) passes the target, the content, and the options of a render to `action` or `action_all`, which passes them to `render_template`.
- With no content, no block, and a target that answers no `render_in`, `render_template` renders the options with that view: `@view_context.render(formats: [ :html ], **rendering)`. So the partial runs in the view of the template that called `turbo_stream`.
- The gem then reads such a partial in the view of each template that calls an action on `turbo_stream` with a literal `partial:`, as it reads a partial that a template renders by a literal name.

## What the gem ships

The contract writes no signature. It ships as a contract that `renders` through `Turbo::StreamsHelper#turbo_stream`: its premises are the seventeen methods below, and the gem reads a partial in the view of the templates that stream it only where the app holds the reviewed bodies of all of them. Elsewhere such a partial runs in the view of no one owner, and `sigfactory untyped` gives the reason, which names the method that the app holds another body of.

## What it stands on

- The marker lines of `stands_on` in the locked turbo-rails: `turbo_stream`, the builder's `initialize`, each action, `action`, `action_all`, and the render in `render_template`.
- `stream_partials_conformance.rb` runs on the locked archives of turbo-rails and Action View. It loads Turbo's stream helper and tag builder, and renders a partial that writes the id of its view through each action, from a view of its own. It sees that the partial ran with the very view that called `turbo_stream`, and that content given in place of `partial:` is what the action renders.

## What it assumes

- The target of the action answers no `render_in`, so the action renders the partial and not the target. A symbol, a string, and a record answer none.
- No file of the app defines `turbo_stream` or the actions again.

Reflect leaves a call with a block out: some versions of turbo-rails render the block in place of the partial.

It gives no type, only the view a partial is read in, and the conformance sees that view.

## What Lean proves

`StreamPartials.lean` models `render_template` on whether the target answers `render_in`, the content, a block, and the partial.

- `the_partial_runs_in_the_calling_view`: for every app, every view, and every partial, a call with a target that answers no `render_in`, no content, and no block renders the partial in the view that called turbo_stream.
- `content_comes_first` and `a_rendering_target_comes_first`: content, or a target that answers `render_in`, takes the partial's place.
- `agrees_sound`: the checker that `certify` asks about one run holds that each action the contract names rendered its partial in that view.
