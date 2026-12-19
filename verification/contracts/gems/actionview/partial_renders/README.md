# Partial renders

Where a partial runs when Action View's own render renders it by a name written as a literal: `render "total"` and `render partial: "orders/total"` in a template, with or without `object:` and `collection:`, and `render partial: "orders/total"` in a controller or a mailer. Also a name a controller writes to an instance variable as a literal, which its template renders with `render @above` or `render partial: @above`.

## What it gives

- In a view, `render` passes the view itself to the renderer: a String as `partial:`, and a Hash as it is. The renderer picks the partial, object, or collection renderer for a String partial, and each one renders the template with the view it was given. So the partial runs in the view of the template that renders it.
- In a controller or a mailer, `render` reaches `render_to_body` and `_render_template`, which render the options with the view that `view_context` makes: an instance of the owner's `view_context_class`. So the partial runs in that owner's view.
- A name with no slash is looked for in the lookup context's prefixes: the controller's `controller_path`, then each superclass's down to the first abstract one.
- A controller hands its instance variables, but the protected ones, to the view that `view_context` makes (`view_assigns`), and the view sets each of them on itself (`assign`). So a template that renders a variable renders the name its controller wrote, in that controller's view.
- The gem then reads a partial that a template, a controller, or a mailer renders by a literal name in the views of each of them, and a partial whose name a controller writes to a variable that a template renders in that controller's view.

## What the gem ships

The contract writes no signature. It ships as a contract that `renders` through `ActionView::Helpers::RenderingHelper#render`: its premises are the methods below, and the gem reads such a partial in the views of what renders it only where the app holds the reviewed bodies of all of them. Elsewhere the checker does not read the partial, and `sigfactory untyped` gives the reason, which names the method that the app holds another body of. A partial that Turbo's stream actions render is read in the views of the templates that stream it only where this contract stands too.

With types from bodies on, the gem also types an instance variable a template reads where this contract stands: the view sets on itself what its controller wrote (`view_assigns` and `assign` above), so the template reads the type decided for the controller's variable, where every render of the template comes after a write of it.

## What it stands on

- The marker lines of `stands_on` in the locked actionview: the render helper, the view's renderer, the renderer's dispatch to the partial, object, and collection renderers, each renderer's call of the template with the view, the collection cache's block, a controller's `render_to_body`, `_render_template`, and `view_context`, and the prefixes of the lookup context.
- The marker lines in the locked actionpack: the controller's `render` and `render_to_body` along the modules that Action Controller stacks on them, which pass a partial render on unchanged.
- `partial_renders_conformance.rb` runs on the locked archives of actionview and actionpack. It renders a partial that writes the id of its view through each form, from a view of its own and from a controller of its own with a made-up controller path. It sees that the partial ran with the very view that rendered it, or with a view of the controller's view class, and that the controller's prefixes are its own path and then its superclass's. It also renders a template of the controller that renders two variables the controller wrote, one a Hash with `partial:` and one a bare name, and sees both partials run with the controller's view.

## What it assumes

- The name of the partial is a literal the code writes, so the partial is the one the name finds.
- A render given a `layout:` or a block renders the partial in the same view, which the conformance does not see.
- No file of the app defines `render`, `render_to_body`, or `view_context` again.
- A variable a template renders holds a name its controller wrote as a literal, and nothing else sets it, as `instance_variable_set` would. Reflect gives the variable no partial when any write of it is not a literal, is outside a controller that owns templates, or is in a controller another owner inherits from.

Reflect finds a name with no slash in the prefixes of the owner that renders it, and, where that owner is not known, in the folder of the caller and then in application/.

## What Lean proves

`PartialRenders.lean` models the bodies the contract stands on: a template's render hands its own view down to the partial, object, or collection renderer, each of which renders the template with that view, and a controller's render makes one view with `view_context`, from its `view_assigns`, and hands it down the same way; `_prefixes` is the class's own path, then its superclass's, up to an abstract one, and a bare name is looked for in them in order.

- `runs_with_its_view`: for every app, a partial rendered from a view by any form runs with that very view, once per item of a collection.
- `runs_with_the_view_context`: a partial a controller or a mailer renders runs with its one view context.
- `assigned_reads_the_controller`: a variable a template reads holds what the controller wrote at that name.
- `prefixes_start_with_its_own` and `bare_name_first_prefix`: a bare name finds the partial in the controller's own path first.
- `agrees_sound`: the checker that `certify` asks about one run holds what the conformance saw to the model.

The contract gives no type, only the view a partial is read in.

## Collection paths

One caller renders each item through `collection_with_template`. Another
can use `collection_into_buffer` instead when a collection of ERB partials
needs no layout or cache. Both pass the same view to each item.

In `stands_on`, a list of lists names alternative sets of lines. All
lines in one set must be present together. Each `renders` entry gives
one reviewed caller body and the methods that path needs. A change to
the buffer method therefore stops the caller that can use it even if
the other path still works.
