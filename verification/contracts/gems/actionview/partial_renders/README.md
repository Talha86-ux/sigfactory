# Partial renders

Where a partial runs when Action View's own render renders it by a name written as a literal: `render "total"` and `render partial: "orders/total"` in a template, with or without `object:` and `collection:`, and `render partial: "orders/total"` in a controller or a mailer.

## What it gives

- In a view, `render` passes the view itself to the renderer: a String as `partial:`, and a Hash as it is. The renderer picks the partial, object, or collection renderer for a String partial, and each one renders the template with the view it was given. So the partial runs in the view of the template that renders it.
- In a controller or a mailer, `render` reaches `render_to_body` and `_render_template`, which render the options with the view that `view_context` makes: an instance of the owner's `view_context_class`. So the partial runs in that owner's view.
- A name with no slash is looked for in the lookup context's prefixes: the controller's `controller_path`, then each superclass's down to the first abstract one.
- The gem then reads a partial that a template, a controller, or a mailer renders by a literal name in the views of each of them.

## What the gem ships

The contract writes no signature. It ships as a contract that `renders` through `ActionView::Helpers::RenderingHelper#render`: its premises are the methods below, and the gem reads such a partial in the views of what renders it only where the app holds the reviewed bodies of all of them. Elsewhere the partial runs in the view of no one owner, and `sigfactory untyped` gives the reason, which names the method that the app holds another body of. A partial that Turbo's stream actions render is read in the views of the templates that stream it only where this contract stands too.

## What it stands on

- The marker lines of `stands_on` in the locked actionview: the render helper, the view's renderer, the renderer's dispatch to the partial, object, and collection renderers, each renderer's call of the template with the view, the collection cache's block, a controller's `render_to_body`, `_render_template`, and `view_context`, and the prefixes of the lookup context.
- The marker lines in the locked actionpack: the controller's `render` and `render_to_body` along the modules that Action Controller stacks on them, which pass a partial render on unchanged.
- `partial_renders_conformance.rb` runs on the locked archives of actionview and actionpack. It renders a partial that writes the id of its view through each form, from a view of its own and from a controller of its own with a made-up controller path. It sees that the partial ran with the very view that rendered it, or with a view of the controller's view class, and that the controller's prefixes are its own path and then its superclass's.

## What it assumes

- The name of the partial is a literal the code writes, so the partial is the one the name finds.
- A render given a `layout:` or a block renders the partial in the same view, which the conformance does not see.
- No file of the app defines `render`, `render_to_body`, or `view_context` again.

Reflect finds a name with no slash in the folder of the template that renders it, and then in application/. That is the controller's first prefix for a template in its controller's folder, but not for a shared partial or a controller under another base.

The contract has no Lean model: it gives no type, only the view a partial is read in, and the conformance sees that view.
