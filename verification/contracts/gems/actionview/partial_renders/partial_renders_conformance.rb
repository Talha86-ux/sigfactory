# frozen_string_literal: true

# Renders a partial through each form of Action View's render, from a
# view and from a controller of its own, and hands the contract whether
# the partial ran with the very view that rendered it, and the prefixes a
# bare name is looked for in.
#
# It runs on the archives: the form installs the locked actionview and
# actionpack, and the locked dependencies of both, for a child Ruby, and
# holds the files to the plan's digests. It boots no application.

require_relative "../../../conformance"
require_relative "partial_renders"

Contracts::Conformance.run("partial_renders", on: :archives, dependencies_of: %w[actionview actionpack]) do |check|
  require "active_support/all"
  require "action_view"
  require "action_view/testing/resolvers"
  require "action_controller"
  require "action_dispatch/testing/test_request"
  require "action_dispatch/testing/test_response"

  # The partial writes the id of the view it runs in, and the id of the
  # controller of that view and whether the view is of that controller's
  # view class, so the page says who rendered it.
  seen = "<%= object_id %>|<%= controller.object_id %>|<%= controller && self.class.equal?(controller.class.view_context_class) %>;"
  # A template compiles into the view class it first renders in, so the
  # views and the controller read their own resolvers.
  files = { "boards/_seen.html.erb" => seen, "application/_seen.html.erb" => "application", "application/_fallback.html.erb" => "fallback",
            "boards/assigned.html.erb" => "<%= render @above %><%= render partial: @below %>" }
  resolver = ActionView::FixtureResolver.new(files)
  view_class = ActionView::Base.with_empty_template_cache
  new_view = -> { view_class.new(ActionView::LookupContext.new([resolver], {}, %w[boards application]), {}, nil) }
  application = Class.new(ActionController::Base) { def self.controller_path = "application" }
  boards = Class.new(application) { def self.controller_path = "boards" }
  boards.view_paths = [ActionView::FixtureResolver.new(files)]
  forms = {
    "bare" => ["seen"],
    "partial" => [{ partial: "boards/seen" }],
    "object" => [{ partial: "boards/seen", object: 1 }],
    "collection" => [{ partial: "boards/seen", collection: [1, 2] }]
  }

  check.holds("a view renders the partial a bare name finds in its first prefix, and in application when that has none") do
    view = new_view.()
    view.render("seen").start_with?(view.object_id.to_s) && view.render("fallback") == "fallback"
  end
  from_view = check.observing do
    forms.to_h do |form, args|
      view = new_view.()
      pages = view.render(*args).to_s.split(";")
      [form, !pages.empty? && pages.all? { _1.start_with?("#{view.object_id}|") }]
    end
  end
  from_controller = check.observing do
    forms.to_h do |form, args|
      controller = boards.new
      controller.set_request!(ActionDispatch::TestRequest.create)
      controller.set_response!(ActionDispatch::TestResponse.new)
      options = args.first.is_a?(Hash) ? args.first : { partial: args.first }
      controller.render(**options)
      pages = Array(controller.response_body).join.split(";")
      [form, !pages.empty? && pages.all? { _1.end_with?("|#{controller.object_id}|true") }]
    end
  end
  # A template renders a name the controller wrote to its variables, as
  # a hash with partial: and as the name itself.
  assigned = check.observing do
    controller = boards.new
    controller.set_request!(ActionDispatch::TestRequest.create)
    controller.set_response!(ActionDispatch::TestResponse.new)
    controller.instance_variable_set(:@above, { partial: "boards/seen" })
    controller.instance_variable_set(:@below, "seen")
    controller.render(template: "boards/assigned")
    pages = Array(controller.response_body).join.split(";")
    pages.size == 2 && pages.all? { _1.end_with?("|#{controller.object_id}|true") }
  end
  prefixes = check.observing { boards.new.lookup_context.prefixes }
  check.saw(view: from_view, controller: from_controller, assigned:, prefixes:)
end
