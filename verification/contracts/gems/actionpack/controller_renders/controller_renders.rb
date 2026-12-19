# frozen_string_literal: true

# The contract of what a controller's render gives when it returns: the
# body it set. Abstract Controller's render ends by assigning the body
# that render_to_body made, and an assignment gives the value assigned.
# Action Controller's render_to_body gives what a renderer made (json
# turns its value into a String), else what Action View rendered, else
# the value of plain:, html:, or body:, else " ". The instrumented render
# gives what the method it calls gave. Action View's Template#render
# gives what the template's compiled method ends with, made a String
# where it is the buffer: ERB, Builder, and Raw compile to code that ends
# with the buffer, unless the template ends the method early with
# `return` or writes the buffer itself.
#
# The type has two overloads. The first takes only the keys whose
# value the chain above settles: a template name, the template and
# layout options, and plain:, html:, and body: with Strings. A streamed
# render (stream: true), a body: of another value, inline: (whose text
# may end with `return`), and a renderer's key such as json: are not
# among them, so such a render reaches the second overload, which gives
# untyped, and sigfactory keeps the value of a call with an untyped
# argument only where both overloads agree.
# The booted app says whether a renderer is added under a key the first
# overload takes, and whether every template under the view paths of its
# controllers has one of those handlers and ends with the buffer (the
# plain_renders gate); where not, render keeps the skeleton's type. What
# is left to take for true is in the `assumes` lines. README.md beside
# this file says what it stands on.
#
# Boundary: this file writes no signature of its own: the gem ships the
# type. It loads no gem; controller_renders_conformance.rb loads Action
# Pack and Action View.

require_relative "../../../contract"

module Contracts
  class ControllerRenders < Contract
    about "A controller's render gives the String body it set when it passes only template options and String values for plain:, html:, and body:, in an app whose templates end with their buffer; any other render is untyped."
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
      ],
      "lib/action_view/template.rb" => [
        "ActionView::Template#render: result.is_a?(OutputBuffer) ? result.to_s : result"
      ],
      "lib/action_view/template/handlers/erb.rb" => [
        "ActionView::Template::Handlers::ERB#call: self.class.erb_implementation.new(erb, options).src"
      ],
      "lib/action_view/template/handlers/erb/erubi.rb" => [
        'ActionView::Template::Handlers::ERB::Erubi#initialize: properties[:postamble]  ||= "#{properties[:bufvar]}"'
      ],
      "lib/action_view/template/handlers/builder.rb" => [
        'ActionView::Template::Handlers::Builder#call: "output_buffer.to_s"'
      ],
      "lib/action_view/template/handlers/raw.rb" => [
        'ActionView::Template::Handlers::Raw#call: "#{source.inspect}.html_safe;"'
      ]
    at_run_time "ActionController::Renderers::RENDERERS", guarded: "the booted app holds no renderer under a key the first overload takes " \
      "(the plain_renders gate), so a render through it reaches no renderer; where it holds one, render keeps the skeleton's type"
    at_run_time "ActionView::Template.template_handler_extensions", guarded: "the booted app registers Action View's own ERB, Builder, and Raw handlers " \
      "under the extensions of every template under the view paths of its controllers, and ERB's erb_implementation is Action View's Erubi " \
      "(the plain_renders gate); where not, render keeps the skeleton's type"
    observed_by "controller_renders_conformance"
    assumes "no module defines render ahead of Action Pack's in a controller where the booted app cannot see it"
    assumes "no helper a template calls replaces the view's buffer without putting it back, and no controller adds a view path after the app booted"

    # The keys the first overload takes. A render that passes another key,
    # stream: true among them, a renderer's key such as json:, or a hash
    # the text does not spell, reaches only the second overload, which
    # gives untyped. plain:, html:, and body: take a String, so
    # the body render_to_body gives back is that String; body: nil gives
    # " ".
    OPTIONS = "?action: untyped, ?template: untyped, ?partial: untyped, ?plain: ::String, ?html: ::String, " \
              "?body: ::String?, ?status: untyped, ?layout: untyped, ?formats: untyped, ?content_type: untyped, ?locals: untyped, ?location: untyped"
    TYPE = "(?(::String | ::Symbol) template, #{OPTIONS}) -> ::String | (*untyped, **untyped) -> untyped"

    gives "ActionController::Instrumentation#render", TYPE,
      by: ["ActionController::Instrumentation#render", "ActionController::Rendering#render", "AbstractController::Rendering#render",
           "ActionController::Rendering#render_to_body", "ActionController::Renderers#render_to_body", "ActionView::Rendering#render_to_body",
           "ActionView::Rendering#_render_template", "ActionController::Streaming#_render_template", "ActionView::Template#render"],
      expands: "plain_renders"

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
            "module ActionController\n  module Instrumentation\n    def render: #{TYPE}\n  end\nend\n"
      probe.with(ruby: "", rbs:)
      probe.accepts "desk.render(plain: \"ok\")", desk: "::Desk", as: "::String"
      # An untyped value passes for any type, so a refusal shows the String
      # and an Integer that passes shows untyped.
      probe.refuses "desk.render(:show, status: 422)", desk: "::Desk", as: "::Integer"
      probe.accepts "desk.render(json: {}, stream: true)", desk: "::Desk", as: "::Integer"
      probe.accepts "desk.render(body: 1)", desk: "::Desk", as: "::Integer"
      # inline: compiles its text as a template, which `return` can end.
      probe.accepts "desk.render(inline: \"<% return 5 %>\")", desk: "::Desk", as: "::Integer"
      probe.refuses "desk.render(plain: \"ok\").nothing", desk: "::Desk", because: "Ruby::NoMethod"
    end
  end
end
