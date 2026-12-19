# Controller renders

What a controller's `render` gives when it returns: the String body it set.
This is a conditional type. It holds for the ordinary use of `render`, and the gem lists what it takes for true (`sigfactory assumed`).

## What the gem writes

- `ActionController::Instrumentation#render` returns `::String`. The parameters stay as the skeleton writes them.

## What it stands on

- `AbstractController::Rendering#render` ends with `self.response_body = rendered_body`, so it gives what `render_to_body` made.
- `ActionController::Renderers#render_to_body` gives what a renderer made, else what `ActionController::Rendering#render_to_body` gives: Action View's body, else the value of `plain:`, `html:`, or `body:`, else `" "`.
- `ActionView::Rendering#render_to_body` gives the rendered template's body, a String.
- `ActionController::Streaming#_render_template` gives a streaming body for `stream: true`.
- `controller_renders_conformance.rb` renders `plain:`, `html:`, `json:`, `inline:`, and `body: nil` on a controller of its own and sees a String each time.

## What it assumes

- No render passes `stream: true`.
- The values of `plain:`, `html:`, and `body:` are Strings, and `json:`, `js:`, and `xml:` are values that Rails turns into a String.
- No app or gem adds a renderer with `ActionController.add_renderer`, and no module defines `render` ahead of Action Pack's.

## What Lean proves

`ControllerRenders.lean` models the chain for every application: a renderer's value, Action View's body, and the value of `plain:`, `html:`, or `body:`, each taken with Ruby's `||`, the statements that may raise before each method's end, and any number of forwarders around Abstract Controller's `render`.

- `render_gives_a_string`: a render that returns gives a String, under the hypothesis that each of the three sources is a String, nil, or false. The assumptions above stand for that hypothesis.
- `a_stream_breaks_it` and `a_body_of_another_value_breaks_it`: a streamed render, and a `body:` that is not a String, give another value, so the hypothesis cannot be dropped.
- `render_gives_what_it_assigned` and `forwards_give_the_inner_result`: the result is the body `render` assigned, through every forwarder.
- `agrees_sound`: the checker that `certify` asks about one run holds each observed render to a String that is the response's body.
