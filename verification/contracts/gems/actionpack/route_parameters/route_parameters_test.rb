# frozen_string_literal: true

# What the route parameters contract writes on a made-up run: an
# interface of the typed keys and a params of that type on the class that
# holds them, and nothing with no controller ancestry, when no
# conformance ran, or where no key holds.

require "minitest/autorun"
require "fileutils"
require "tmpdir"
require_relative "../../../contract_case"
require_relative "route_parameters"

class RouteParametersTest < Minitest::Test
  include Contracts::ContractCase

  BEFORE = "class ::Parcel\nend\n"
  CONTROLLERS = [{ owner: "ApplicationController", parent: "ActionController::Base", path: "app/controllers/application_controller.rb", line: 1 },
    { owner: "ParcelsController", parent: "ApplicationController", path: "app/controllers/parcels_controller.rb", line: 1 }].freeze
  ANCESTRY = { contracts: { strong_parameters: { written: true, sources: {}, controllers: CONTROLLERS } } }.freeze
  # Made-up evidence, for a run with no lock and no archives.
  SOURCES = { "lib/action_dispatch/http/parameters.rb" => { gem: "actionpack-0.0.0", sha256: "f" * 64 } }.freeze
  FILES = {
    "app/controllers/application_controller.rb" => "class ApplicationController < ActionController::Base\nend\n",
    "app/controllers/parcels_controller.rb" => <<~RUBY
      class ParcelsController < ApplicationController
        def index = params[:page]
        def show = params[:id]
        def edit = params["id"]
      end
    RUBY
  }.freeze
  CLASSES = { "ParcelsController" => { "ancestors" => %w[ParcelsController ApplicationController], "modules" => [], "wrapper" => nil } }.freeze
  def seen(routes) = { routes:, dynamic: false, blocks: 0, unresolved: [], classes: CLASSES, hooks: {} }
  ROUTES = [{ class: "ParcelsController", action: "index", required: [] }, { class: "ParcelsController", action: "show", required: ["id"] },
    { class: "ParcelsController", action: "edit", required: ["id"] }].freeze

  # A run on an application with these files, and a view that calls no
  # method on its controller.
  def run_on(files = FILES, **options)
    Dir.mktmpdir do |root|
      files.merge("app/views/parcels/show.html.erb" => "<%= @code %>\n").each do |path, text|
        FileUtils.mkdir_p(File.dirname(File.join(root, path)))
        File.write(File.join(root, path), text)
      end
      written("route_parameters", text: BEFORE, files:, root:, report: ANCESTRY, sources: SOURCES, **options)
    end
  end

  WRITTEN = <<~RBS
    class ::Parcel
    end
    interface ::_ParcelsControllerRouteParameters
      def []: (:id | "id") -> ::String
            | (::String | ::Symbol) -> ::ActionController::parameter_value
    end
    class ::ParcelsController
      def params: () -> (::ActionController::Parameters & ::_ParcelsControllerRouteParameters)
    end
  RBS

  def test_a_key_every_route_gives_is_typed_on_the_class_that_reads_it
    text, report = run_on(seen: seen(ROUTES))
    assert_equal WRITTEN, text
    assert report[:written]
    assert_equal({ "ParcelsController" => ["id"] }, report[:typed])
  end

  def test_a_route_with_no_segment_for_the_key_leaves_the_signatures_as_they_are
    routes = ROUTES + [{ class: "ParcelsController", action: "show", required: [] }]
    text, report = run_on(seen: seen(routes))
    assert_equal BEFORE, text
    assert_empty report[:typed]
  end

  def test_a_class_that_defines_params_keeps_its_own
    files = FILES.merge("app/controllers/parcels_controller.rb" => FILES.fetch("app/controllers/parcels_controller.rb").sub("def index", "def params = super\n  def index"))
    text, = run_on(files, seen: seen(ROUTES))
    assert_equal BEFORE, text
  end

  def test_no_controller_ancestry_leaves_the_signatures_as_they_are
    assert_equal [BEFORE, { unresolved: "no verified controller ancestry" }],
      written("route_parameters", text: BEFORE, report: { contracts: { strong_parameters: { controllers: [] } } })
  end

  def test_no_conformance_leaves_the_signatures_as_they_are
    assert_equal [BEFORE, { unresolved: "no conformance ran" }], written("route_parameters", text: BEFORE, files: FILES, report: ANCESTRY)
  end
end
