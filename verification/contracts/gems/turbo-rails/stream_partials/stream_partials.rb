# frozen_string_literal: true

# The contract of the partials Turbo's stream actions render: a template
# that calls `turbo_stream.replace :target, partial: "name"` (or another
# action of the list) renders the partial with its own view, so the
# partial runs in that view. README.md beside this file says what it
# stands on.
#
# Boundary: this file reads what the conformance saw. It writes no
# signature: the gem reads such a partial in the view of the template
# that calls the action. It loads no gem of the application;
# stream_partials_conformance.rb does, in a child Ruby.

require_relative "../../../contract"

module Contracts
  class StreamPartials < Contract
    about "A partial a Turbo stream action renders: an action called on turbo_stream with a target, no content, no block, " \
      "and partial:, renders the partial with the view that called turbo_stream."

    BUILDER = "Turbo::Streams::TagBuilder"
    # The actions that take a target and the options of a render. Reflect
    # reads the same list (Sigfactory::Reflect::STREAM_ACTIONS).
    ACTIONS = %w[replace replace_all update update_all append append_all prepend prepend_all before before_all after after_all].freeze

    stands_on "turbo-rails",
      "app/helpers/turbo/streams_helper.rb" => ["Turbo::StreamsHelper#turbo_stream: Turbo::Streams::TagBuilder.new(self)"],
      "app/models/turbo/streams/tag_builder.rb" => [
        "Turbo::Streams::TagBuilder#initialize: @view_context = view_context",
        "Turbo::Streams::TagBuilder#replace: action :replace, target, content, method: method, **rendering, &block",
        "Turbo::Streams::TagBuilder#replace_all: action_all :replace, targets, content, method: method, **rendering, &block",
        "Turbo::Streams::TagBuilder#update: action :update, target, content, method: method, **rendering, &block",
        "Turbo::Streams::TagBuilder#update_all: action_all :update, targets, content, method: method, **rendering, &block",
        "Turbo::Streams::TagBuilder#append: action :append, target, content, **rendering, &block",
        "Turbo::Streams::TagBuilder#append_all: action_all :append, targets, content, **rendering, &block",
        "Turbo::Streams::TagBuilder#prepend: action :prepend, target, content, **rendering, &block",
        "Turbo::Streams::TagBuilder#prepend_all: action_all :prepend, targets, content, **rendering, &block",
        "Turbo::Streams::TagBuilder#before: action :before, target, content, **rendering, &block",
        "Turbo::Streams::TagBuilder#before_all: action_all :before, targets, content, **rendering, &block",
        "Turbo::Streams::TagBuilder#after: action :after, target, content, **rendering, &block",
        "Turbo::Streams::TagBuilder#after_all: action_all :after, targets, content, **rendering, &block",
        "Turbo::Streams::TagBuilder#action: template = render_template(target, content, allow_inferred_rendering: allow_inferred_rendering, **rendering, &block)",
        "Turbo::Streams::TagBuilder#action_all: template = render_template(targets, content, allow_inferred_rendering: allow_inferred_rendering, **rendering, &block)",
        "Turbo::Streams::TagBuilder#render_template: @view_context.render(formats: [ :html ], **rendering)"
      ]
    at_run_time "the view that calls turbo_stream", free: "the builder keeps the view it was made with, and the gem reads the partial in the view of each template that calls it"
    at_run_time "the target", assumed: "a target written in the call answers no render_in, as a symbol, a string, and a record do; a target that answers it renders itself in place of the partial"
    # It renders a partial through each action from a view of its own, in
    # a child Ruby on the locked archives.
    observed_by "stream_partials_conformance", on: :archives
    assumes "the target of the action answers no render_in, so the action renders the partial and not the target",
      "no file of the application defines turbo_stream or the actions again"

    BY = ["Turbo::StreamsHelper#turbo_stream", "#{BUILDER}#initialize", *ACTIONS.map { "#{BUILDER}##{_1}" },
          "#{BUILDER}#action", "#{BUILDER}#action_all", "#{BUILDER}#render_template"].freeze
    renders BY.first, by: BY

    # What the conformance must see: for each action, whether the partial
    # ran with the very view that called turbo_stream.
    SAME = ACTIONS.to_h { [_1, true] }.freeze
    SEEN = { "same" => SAME }.freeze

    # Lean decides what the conformance saw for each action against the
    # actions the contract names.
    def self.certify(lean, report, _signatures)
      seen = report.fetch("observations").fetch("same").map { |action, same| lean.tuple(lean.string(action), (same == true).to_s) }
      lean.decide "agrees", lean.list(ACTIONS.map { lean.string(_1) }), lean.list(seen),
        about: "Each action rendered its partial with the view that called turbo_stream."
    end

    def self.write(page)
      page.observed(**SEEN)
    end
  end
end
