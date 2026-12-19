# frozen_string_literal: true

# The contract of what a controller's render gives when it returns: the
# body it set. Abstract Controller's render ends by assigning the body
# that render_to_body made, and an assignment gives the value assigned.
# Action Controller's render_to_body gives what a renderer made (json
# turns its value into a String), else what Action View rendered (the
# template's body, a String), else the value of plain:, html:, or body:,
# else " ". The instrumented render gives what the method it calls gave.
#
# This is a conditional type, kept apart from the exact ones: it holds
# for the ordinary use of render, and the gem says what it takes for
# true. A streamed render (stream: true) gives a streaming body, a body:
# that is not a String gives that value, and a renderer that an app or a
# gem adds gives whatever it returns. README.md beside this file says
# what it stands on.
#
# Boundary: this file writes no signature of its own: the gem ships the
# type. It loads no gem; controller_renders_conformance.rb loads Action
# Pack and Action View.

require_relative "../../../contract"

module Contracts
  class ControllerRenders < Contract
    about "A controller's render gives the String body it set, for an ordinary render: no stream:, string values for plain:, html:, and body:, and Rails' own renderers."
    after "controller_results"

    stands_on "actionpack",
      "lib/abstract_controller/rendering.rb" => [
        "AbstractController::Rendering#render: rendered_body = render_to_body(options)",
        "AbstractController::Rendering#render: self.response_body = rendered_body"
      ],
      "lib/action_controller/metal/rendering.rb" => [
        "ActionController::Rendering#render: raise ::AbstractController::DoubleRenderError if response_body",
        "ActionController::Rendering#render_to_body: super || _render_in_priorities(options) || \" \""
      ],
      "lib/action_controller/metal/renderers.rb" => [
        "ActionController::Renderers#render_to_body: _render_to_body_with_renderer(options) || super"
      ],
      "lib/action_controller/metal/instrumentation.rb" => [
        "ActionController::Instrumentation#render: render_output = nil",
        "ActionController::Instrumentation#render: render_output"
      ],
      "lib/action_controller/metal/streaming.rb" => [
        "ActionController::Streaming#_render_template: if options.delete(:stream)"
      ]
    stands_on "actionview",
      "lib/action_view/rendering.rb" => [
        "ActionView::Rendering#render_to_body: _render_template(options)"
      ]
    at_run_time "ActionController::Renderers::RENDERERS", assumed: "the renderers are the ones Rails adds, which give a String for a String or a value that turns into one"
    observed_by "controller_renders_conformance"
    assumes "no render passes stream: true; a streamed render gives a streaming body, not a String"
    assumes "the values of plain:, html:, and body: are Strings, and json:, js:, and xml: are values Rails turns into a String"
    assumes "no app or gem adds a renderer with ActionController.add_renderer, and no module defines render ahead of Action Pack's in a controller"

    gives "ActionController::Instrumentation#render", "(*untyped) -> ::String",
      by: ["ActionController::Instrumentation#render", "ActionController::Rendering#render", "AbstractController::Rendering#render",
           "ActionController::Rendering#render_to_body", "ActionController::Renderers#render_to_body", "ActionView::Rendering#render_to_body",
           "ActionView::Rendering#_render_template", "ActionController::Streaming#_render_template"]

    # What the conformance must see: the class of what each render gave,
    # and whether it is the body of the response.
    SEEN = { "plain" => ["String", true], "html" => ["ActiveSupport::SafeBuffer", true], "json" => ["String", true],
             "inline" => ["ActiveSupport::SafeBuffer", true], "nothing" => ["String", true] }.freeze

    def self.write(page)
      page.observed(**SEEN.transform_keys(&:to_sym))
    end

    # Lean holds what the conformance saw to the model: each render gave
    # a String that is the response's body. The rows are the keys of
    # SEEN, so a row the conformance did not hand over stops here. A
    # class other than String and SafeBuffer is written as another
    # class, so Lean refuses it rather than Ruby.
    CLASSES = { "String" => "string", "ActiveSupport::SafeBuffer" => "safe_buffer" }.freeze

    def self.certify(lean, report, _signatures)
      seen = report.fetch("observations")
      rows = SEEN.keys.map do |name|
        given, body = seen.fetch(name)
        lean.tuple(lean.tag(CLASSES.fetch(given, "other")), body == true ? "true" : "false")
      end
      lean.decide "agrees", lean.list(rows), about: "Each render gave a String that is the response's body."
    end

    def self.examples(probe, _report)
      rbs = "class Desk\n  include ActionController::Instrumentation\nend\n" \
            "module ActionController\n  module Instrumentation\n    def render: (*untyped) -> ::String\n  end\nend\n"
      probe.with(ruby: "", rbs:)
      probe.accepts "desk.render(plain: \"ok\")", desk: "::Desk", as: "::String"
      probe.accepts "desk.render(json: { a: 1 })", desk: "::Desk", as: "::String"
      probe.refuses "desk.render(plain: \"ok\").nothing", desk: "::Desk", because: "Ruby::NoMethod"
    end
  end
end
