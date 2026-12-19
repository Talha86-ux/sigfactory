# Controller renders

What a controller's `render` gives when it returns: the String body it set.
The type has two overloads: the first, for a render that passes only the options listed below, gives `::String`; the second, for any other render, gives `untyped`. The gem lists what it still takes for true (`sigfactory assumed`).

## What the gem writes

- `ActionController::Instrumentation#render`: `(?(::String | ::Symbol) template, ...) -> ::String`, whose keywords are `action:`, `template:`, `partial:`, `layout:`, `status:`, `formats:`, `content_type:`, `locals:`, `location:`, and `plain:`, `html:`, `inline:` with a `::String`, and `body:` with a `::String?`; and `(*untyped, **untyped) -> untyped`.
- `stream:`, `json:`, `js:`, `xml:`, a `body:` of another value, a positional Hash, and a keyword splat reach only the second overload. Where an untyped argument could reach either, sigfactory keeps no type, since the two overloads disagree.

## What it stands on

- `AbstractController::Rendering#render` ends with `self.response_body = rendered_body`, so it gives what `render_to_body` made.
- `ActionController::Renderers#render_to_body` gives what a renderer made, else what `ActionController::Rendering#render_to_body` gives: Action View's body, else the value of `plain:`, `html:`, or `body:`, else `" "`.
- `ActionView::Rendering#render_to_body` gives the rendered template's body, a String.
- `ActionController::Streaming#_render_template` gives a streaming body for `stream: true`.
- `controller_renders_conformance.rb` renders `plain:`, `html:`, `json:`, `inline:`, and `body: nil` on a controller of its own and sees a String each time.

## What it assumes

- No module defines `render` ahead of Action Pack's.

The booted app answers whether a renderer was added with `ActionController.add_renderer` under a key the first overload takes (`ActionController::Renderers::RENDERERS`, read after Action Controller's base classes load). Where one was, the gem leaves `render` as the skeleton writes it.

## What Lean proves

`ControllerRenders.lean` models the chain for every application: a renderer's value, Action View's body, and the value of `plain:`, `html:`, or `body:`, each taken with Ruby's `||`, the statements that may raise before each method's end, and any number of forwarders around Abstract Controller's `render`.

- `render_gives_a_string`: a render that returns gives a String, under the hypothesis that each of the three sources is a String, nil, or false. The first overload's keys give that hypothesis: no renderer's key, no `stream:`, and Strings for `plain:`, `html:`, `inline:`, and `body:`.
- `a_stream_breaks_it` and `a_body_of_another_value_breaks_it`: a streamed render, and a `body:` that is not a String, give another value, so the hypothesis cannot be dropped.
- `render_gives_what_it_assigned` and `forwards_give_the_inner_result`: the result is the body `render` assigned, through every forwarder.
- `agrees_sound`: the checker that `certify` asks about one run holds each observed render to a String that is the response's body.
