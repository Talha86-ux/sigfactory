# frozen_string_literal: true

# Renders a partial through each stream action of Turbo from a view of
# its own, and hands the contract whether the partial ran with the very
# view that called turbo_stream.
#
# It loads Turbo's stream helper and tag builder from the installed
# turbo-rails into stand-in Turbo and Turbo::Streams modules, and never
# requires turbo-rails, which needs a booted application.
#
# It runs on the archives: the form installs the locked turbo-rails and
# actionview, and the locked dependencies of both, for a child Ruby, and
# holds the files to the plan's digests.

require_relative "../../../conformance"
require_relative "stream_partials"

Contracts::Conformance.run("stream_partials", on: :archives, dependencies_of: %w[actionview turbo-rails]) do |check|
  require "active_support/all"
  require "action_view"
  require "action_view/testing/resolvers"

  turbo = Gem.loaded_specs.fetch("turbo-rails").full_gem_path
  Object.const_set(:Turbo, Module.new)
  Turbo.const_set(:Streams, Module.new)
  load File.join(turbo, "app/helpers/turbo/streams/action_helper.rb")
  load File.join(turbo, "app/helpers/turbo/streams_helper.rb")
  load File.join(turbo, "app/models/turbo/streams/tag_builder.rb")

  # The partial writes the id of the view it runs in, so the page says
  # which view rendered it.
  resolver = ActionView::FixtureResolver.new("shared/_seen.html.erb" => "<%= object_id %>")
  view_class = Class.new(ActionView::Base.with_empty_template_cache) { include Turbo::StreamsHelper }
  views = Contracts::StreamPartials::ACTIONS.to_h do |action|
    [action, view_class.new(ActionView::LookupContext.new([resolver]), {}, nil)]
  end
  check.holds("turbo_stream gives a builder that keeps the view it is called in") do
    view = views.values.first
    view.turbo_stream.instance_variable_get(:@view_context).equal?(view)
  end
  same = check.observing do
    views.to_h do |action, view|
      target = action.end_with?("_all") ? ".row" : :row
      page = view.turbo_stream.public_send(action, target, partial: "shared/seen").to_s
      [action, page.include?(">#{view.object_id}</template>") && page.include?(%(action="#{action.delete_suffix('_all')}"))]
    end
  end
  check.holds("content given in place of partial: is what the action renders") do
    view = views.values.first
    !view.turbo_stream.replace(:row, "plain", partial: "shared/seen").to_s.include?(view.object_id.to_s)
  end
  check.saw(same:)
end
