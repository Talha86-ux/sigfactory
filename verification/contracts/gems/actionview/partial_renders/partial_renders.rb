# frozen_string_literal: true

# The contract of the partials Action View's own render renders: a
# template that calls `render "name"` or `render partial: "name"` renders
# the partial with its own view, and a controller or a mailer that does
# renders it with its view context, so the partial runs in those views.
# README.md beside this file says what it stands on.
#
# Boundary: this file reads what the conformance saw. It writes no
# signature: the gem reads such a partial in the views of what renders
# it. It loads no gem of the application; partial_renders_conformance.rb
# does, in a child Ruby.

require_relative "../../../contract"

module Contracts
  class PartialRenders < Contract
    about "A partial Action View renders by a name written as a literal: `render \"name\"` and `render partial: \"name\"`, " \
      "with or without object: and collection:, in a template, a controller, or a mailer, runs with the view that renders it, " \
      "or with the view context of the controller or the mailer that does. A template that renders an instance variable renders the name " \
      "its controller wrote to it, in that controller's view."

    stands_on "actionview",
      "lib/action_view/helpers/rendering_helper.rb" => [
        ["ActionView::Helpers::RenderingHelper#render: view_renderer.render(self, options)",
         "ActionView::Helpers::RenderingHelper#render: view_renderer.render(self, options, &block)"],
        "ActionView::Helpers::RenderingHelper#render: view_renderer.render_partial(self, partial: options, locals: locals, &block)"
      ],
      "lib/action_view/base.rb" => [
        "ActionView::Base#initialize: @view_renderer = ActionView::Renderer.new @lookup_context",
        "ActionView::Base#initialize: assign(assigns)",
        "ActionView::Base#assign: new_assigns.each { |key, value| instance_variable_set(\"@\#{key}\", value) }",
        "ActionView::Base#in_rendering_context: yield @view_renderer"
      ],
      "lib/action_view/renderer/renderer.rb" => [
        ["ActionView::Renderer#render: render_to_object(context, options).body",
         "ActionView::Renderer#render: render_to_object(context, options, &block).body"],
        "ActionView::Renderer#render_to_object: render_partial_to_object(context, options)",
        "ActionView::Renderer#render_partial: render_partial_to_object(context, options, &block).body",
        "ActionView::Renderer#render_partial_to_object: renderer.render_collection_with_partial(collection, partial, context, block)",
        "ActionView::Renderer#render_partial_to_object: renderer.render_object_with_partial(options[:object], partial, context, block)",
        "ActionView::Renderer#render_partial_to_object: renderer.render(partial, context, block)"
      ],
      "lib/action_view/renderer/partial_renderer.rb" => [
        "ActionView::PartialRenderer#render: render_partial_template(context, @locals, template, layout, block)",
        "ActionView::PartialRenderer#render_partial_template: content = template.render(view, locals, add_to_stack: !block) do |*name|",
        ["ActionView::PartialRenderer#find_template: prefixes = path.include?(?/) ? [] : @lookup_context.prefixes",
         "ActionView::PartialRenderer#find_template: prefixes = path.include?(?/) ? EMPTY_PREFIXES : @lookup_context.prefixes"]
      ],
      "lib/action_view/renderer/object_renderer.rb" => [
        "ActionView::ObjectRenderer#render_object_with_partial: render(partial, context, block)",
        "ActionView::ObjectRenderer#render_partial_template: super(view, locals, template, layout, block)"
      ],
      "lib/action_view/renderer/collection_renderer.rb" => [
        "ActionView::CollectionRenderer#render_collection_with_partial: render_collection(collection, context, partial, template, layout, block)",
        [["ActionView::CollectionRenderer#render_collection: collection_with_template(view, template, layout, filtered_collection)"],
         ["ActionView::CollectionRenderer#render_collection: collection_with_template(view, template, layout, filtered_collection, &block)",
          "ActionView::CollectionRenderer#collection_into_buffer: _template.render(view, locals, buffer, implicit_locals: implicit_locals, &block)"]],
        ["ActionView::CollectionRenderer#collection_with_template: content = _template.render(view, locals, implicit_locals: [counter, iteration])",
         "ActionView::CollectionRenderer#collection_with_template: content = _template.render(view, locals, implicit_locals: implicit_locals, &block)"]
      ],
      "lib/action_view/renderer/partial_renderer/collection_caching.rb" => [
        "ActionView::CollectionCaching#cache_collection_render: return yield(collection) unless will_cache?(@options, view)"
      ],
      "lib/action_view/rendering.rb" => [
        ["ActionView::Rendering#render_to_body: _render_template(options)",
         "ActionView::Rendering#render_to_body: _render_template(options, &block)"],
        "ActionView::Rendering#_render_template: context = view_context",
        ["ActionView::Rendering#_render_template: renderer.render_to_object(context, options)",
         "ActionView::Rendering#_render_template: renderer.render_to_object(context, options, &block)"],
        "ActionView::Rendering#view_context: view_context_class.new(lookup_context, view_assigns, self)"
      ],
      "lib/action_view/view_paths.rb" => [
        "ActionView::ViewPaths#lookup_context: ActionView::LookupContext.new(self.class._view_paths, details_for_lookup, _prefixes)",
        "ActionView::ViewPaths#_prefixes: self.class._prefixes",
        ["ActionView::ViewPaths::ClassMethods#_prefixes: local_prefixes + superclass._prefixes",
         "ActionView::ViewPaths::ClassMethods#_prefixes: (local_prefixes + superclass._prefixes).freeze"],
        "ActionView::ViewPaths::ClassMethods#local_prefixes: [controller_path]"
      ]
    stands_on "actionpack",
      "lib/abstract_controller/rendering.rb" => [
        ["AbstractController::Rendering#render: rendered_body = render_to_body(options)",
         "AbstractController::Rendering#render: rendered_body = render_to_body(options, &block)"],
        "AbstractController::Rendering#view_assigns: hash[name.slice(1, name.length)] = instance_variable_get(name)"
      ],
      "lib/action_controller/metal/rendering.rb" => [
        "ActionController::Rendering#render: super",
        "ActionController::Rendering#render_to_body: super || _render_in_priorities(options) || \" \""
      ],
      "lib/action_controller/metal/renderers.rb" => ["ActionController::Renderers#render_to_body: _render_to_body_with_renderer(options) || super"],
      "lib/action_controller/metal/instrumentation.rb" => [
        "ActionController::Instrumentation#render: ActiveSupport::Benchmark.realtime(:float_millisecond) { render_output = super }"
      ],
      "lib/action_controller/metal/streaming.rb" => ["ActionController::Streaming#_render_template: super"]
    at_run_time "the view that renders", free: "a template renders with its own view, and the gem reads the partial in the views of each template that renders it"
    at_run_time "the controller's view context", free: "a controller or a mailer renders with the view its view_context makes, an instance of its view_context_class, and the gem reads the partial in that owner's view"
    at_run_time "the options of the render", assumed: "the name is written as a literal, with no layout: and no block, so the partial is the one the name finds"
    # It renders a partial through each form from a view and from a
    # controller of its own, in a child Ruby on the locked archives.
    observed_by "partial_renders_conformance", on: :archives
    assumes "the name of the partial is a literal the code writes, so Reflect reads the partial it renders",
      "a variable a template renders holds a name its controller wrote as a literal, and nothing else writes it, as by instance_variable_set",
      "a render given a layout: or a block renders the partial in the same view, which the conformance does not see",
      "no file of the application defines render, render_to_body, or view_context again"

    BY = ["ActionView::Helpers::RenderingHelper#render", "ActionView::Base#initialize", "ActionView::Base#assign", "ActionView::Base#in_rendering_context",
          "ActionView::Renderer#render", "ActionView::Renderer#render_to_object", "ActionView::Renderer#render_partial",
          "ActionView::Renderer#render_partial_to_object", "ActionView::PartialRenderer#render", "ActionView::PartialRenderer#render_partial_template",
          "ActionView::PartialRenderer#find_template", "ActionView::ObjectRenderer#render_object_with_partial",
          "ActionView::ObjectRenderer#render_partial_template", "ActionView::CollectionRenderer#render_collection_with_partial",
          "ActionView::CollectionRenderer#render_collection", "ActionView::CollectionRenderer#collection_with_template",
          "ActionView::CollectionCaching#cache_collection_render", "ActionView::Rendering#render_to_body", "ActionView::Rendering#_render_template",
          "ActionView::Rendering#view_context", "ActionView::ViewPaths#lookup_context", "ActionView::ViewPaths#_prefixes",
          "ActionView::ViewPaths::ClassMethods#_prefixes", "ActionView::ViewPaths::ClassMethods#local_prefixes",
          "AbstractController::Rendering#render", "AbstractController::Rendering#view_assigns", "ActionController::Rendering#render", "ActionController::Rendering#render_to_body",
          "ActionController::Renderers#render_to_body", "ActionController::Instrumentation#render", "ActionController::Streaming#_render_template"].freeze
    # Only the second caller can pass the view to a shared buffer. A
    # missing buffer method must not stop the caller that never uses it.
    COLLECTION = "ActionView::CollectionRenderer#render_collection"
    BUFFER = "ActionView::CollectionRenderer#collection_into_buffer"
    renders BY.first, by: BY, bodies: { COLLECTION => "7549748c68cebefd129c51e342d11db3365d8708e42eafbb500b9810cb8836e3" }
    renders BY.first, by: [*BY, BUFFER], bodies: { COLLECTION => "9329515e61c96e88c8cb23761bd5744a4aa58f7f37379d00be6fc7d70ada5323" }

    # The forms the conformance renders through, from a view and from a
    # controller.
    FORMS = %w[bare partial object collection].freeze
    # What the conformance must see: for each form, whether the partial ran
    # with the very view that rendered it, and with a view of the
    # controller's view class when a controller rendered it; and the
    # prefixes a bare name is looked for in.
    SEEN = {
      "view" => FORMS.to_h { [_1, true] },
      "controller" => FORMS.to_h { [_1, true] },
      "assigned" => true,
      "prefixes" => %w[boards application]
    }.freeze

    def self.write(page)
      page.observed(**SEEN)
    end

    # PartialRenders.lean holds what the conformance saw to the model:
    # every form ran with the rendering view, and a bare name was looked
    # for in the prefixes the model gives for its controllers.
    def self.certify(lean, report, _signatures)
      seen = report.fetch("observations")
      forms = ->(key) { lean.list(FORMS.map { seen.fetch(key).fetch(_1) == true ? "true" : "false" }) }
      lean.decide "agrees", forms.("view"), forms.("controller"), seen.fetch("assigned") == true ? "true" : "false",
        lean.list(seen.fetch("prefixes").map { lean.string(_1) }),
        about: "Each form ran the partial with the view that rendered it, in the controller's prefixes."
    end
  end
end
