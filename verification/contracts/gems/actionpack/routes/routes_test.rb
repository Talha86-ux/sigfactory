# frozen_string_literal: true

require "minitest/autorun"
require "tmpdir"
require_relative "../../../contract_case"
require_relative "routes"

class RoutesTest < Minitest::Test
  include Contracts::ContractCase

  MODELS = [{ owner: "Repo" }, { owner: "User" }].freeze

  def test_a_model_file_replaces_to_param_for_its_own_model
    text = "require \"yard\"\nclass Repo < ActiveRecord::Base\n  def to_param\n    full_name\n  end\nend\n"
    assert_equal "Repo", Contracts::Routes.sole_model("app/models/repo.rb", text, MODELS)
  end

  def test_a_shared_file_reaches_any_model
    concern = "module Named\n  def to_param = name\nend\n"
    assert_nil Contracts::Routes.sole_model("app/models/concerns/named.rb", concern, MODELS)
    assert_nil Contracts::Routes.sole_model("app/models/named.rb", concern, MODELS)
    assert_nil Contracts::Routes.sole_model("lib/patch.rb", "class Repo\n  def id = 1\nend\n", MODELS)
    two = "class Repo\n  def to_param = 'a'\nend\nclass User\nend\n"
    assert_nil Contracts::Routes.sole_model("app/models/repo.rb", two, MODELS)
  end

  def test_untyped_helpers_hold_the_url_forms_and_the_routes_left_untyped
    observation = { "paths" => [{ "name" => "root_path" }], "unresolved_helpers" => { "repo_path" => "path segment constraint" } }
    assert_equal %w[root_url repo_path repo_url], Contracts::Routes.untyped_helpers(observation, [{ "name" => "root_path" }])
  end

  # An application whose routes file goes outside the rules: the
  # conformance draws its own block, and the contract types what it saw.
  # The shop draws routes that the rules derive, so the shop pipeline
  # does not hold these bytes.
  APP = {
    "config/routes.rb" => <<~RUBY,
      require "sidekiq/web"

      Parcels::Application.routes.draw do
        devise_for :users
        root to: "parcels#index"
        resources :parcels, only: :show
      end
    RUBY
    "app/controllers/application_controller.rb" => "class ApplicationController < ActionController::Base\nend\n",
    "app/controllers/parcels_controller.rb" =>
      "class ParcelsController < ApplicationController\n  def index\n    redirect_to parcel_path(1, q: \"ink\")\n  end\nend\n",
    "test/parcels_test.rb" => "class ParcelsTest < ActionDispatch::IntegrationTest\n  test \"show\" do\n    get parcel_path(1, q: \"ink\")\n  end\nend\n"
  }.freeze
  PARCEL = { "name" => "parcel_path", "required" => ["id"], "format_segment" => true, "path" => "/parcels/marker-0",
    "parameter_probes" => true, "option_probes" => 7, "query_keys" => ["q"], "unresolved_query_keys" => {}, "included" => true }.freeze
  ROOT = { "name" => "root_path", "required" => [], "format_segment" => false, "path" => "/", "parameter_probes" => false,
    "option_probes" => 7, "query_keys" => [], "unresolved_query_keys" => {}, "included" => true }.freeze
  SEEN = { "paths" => [PARCEL, ROOT], "unresolved_helpers" => { "sidekiq_web_path" => "direct route" } }.freeze
  CONTROLLERS = { contracts: { strong_parameters: { sources: { "lib/action_controller/base.rb" => {} },
    controllers: [{ owner: "ApplicationController", parent: "ActionController::Base" },
      { owner: "ParcelsController", parent: "ApplicationController" }] } }, models: [] }.freeze
  SOURCES = Contracts::Routes.premises.values.flat_map(&:keys).to_h { [_1, { gem: "actionpack-0.0.0", sha256: "0" * 64, lines: [1] }] }
  BEFORE = "class ::Parcel\nend\n"
  # What the module that this contract was moved from wrote for this run.
  WRITTEN = <<~RBS
    class ::Parcel
    end
    module ::ActionDispatch::Routing
      interface _PathParameter
        def to_param: () -> ::String?
      end
    end
    class ::ApplicationController
      def parcel_path: ((::String | ::Integer | ::ActionDispatch::Routing::_PathParameter), ?(::String | ::Symbol)?, ?anchor: ::String?, ?q: ::String) -> ::String
               | ((::String | ::Integer | ::ActionDispatch::Routing::_PathParameter), format: (::String | ::Symbol)?, ?anchor: ::String?, ?q: ::String) -> ::String
               | (id: (::String | ::Integer | ::ActionDispatch::Routing::_PathParameter), ?format: (::String | ::Symbol)?, ?anchor: ::String?, ?q: ::String) -> ::String
      def root_path: (?anchor: ::String?) -> ::String
               | (format: (::String | ::Symbol)?, ?anchor: ::String?) -> ::String
      def parcel_url: (*untyped) ?{ (*untyped, **untyped) -> untyped } -> untyped
      def root_url: (*untyped) ?{ (*untyped, **untyped) -> untyped } -> untyped
      def sidekiq_web_path: (*untyped) ?{ (*untyped, **untyped) -> untyped } -> untyped
      def sidekiq_web_url: (*untyped) ?{ (*untyped, **untyped) -> untyped } -> untyped
    end
  RBS

  def application(files = APP)
    Dir.mktmpdir do |root|
      files.each do |path, text|
        FileUtils.mkdir_p(File.dirname(File.join(root, path)))
        File.write(File.join(root, path), text)
      end
      yield root
    end
  end

  def test_a_draw_block_of_its_own_gets_the_signatures_the_module_wrote
    application do |root|
      text, report = written("routes", text: BEFORE, files: APP, report: CONTROLLERS, root:, sources: SOURCES, seen: SEEN)
      assert_equal WRITTEN, text
      assert_equal [["ApplicationController"], %w[parcel_url root_url sidekiq_web_path sidekiq_web_url]], report.values_at(:roots, :untyped_helpers)
      assert_equal SEEN, report.fetch(:observation)
    end
  end

  def test_the_plan_asks_for_the_body_and_the_query_keys
    application do |root|
      asked = JSON.parse(JSON.generate(Contracts::Routes.asked(root)))
      body = asked.fetch("config/routes.rb").fetch("body")
      assert_equal [["sidekiq/web"], "Parcels::Application", 4], body.values_at("requires", "application", "line")
      assert_equal [["parcel_path", "q", "app/controllers/parcels_controller.rb"], ["parcel_path", "q", "test/parcels_test.rb"]],
        asked.fetch("{app/controllers,test}/**/*.rb").map { _1.values_at("helper", "key", "path") }
    end
  end

  def test_a_routes_file_it_does_not_read_stops_it
    application(APP.merge("config/routes.rb" => "load \"engine.rb\"\nRails.application.routes.draw do\n  root \"a#b\"\nend\n")) do |root|
      assert_equal [BEFORE, { unresolved: "unsupported route declaration" }],
        written("routes", text: BEFORE, files: APP, report: CONTROLLERS, root:, sources: SOURCES, seen: SEEN)
    end
    application(APP.except("config/routes.rb")) do |root|
      assert_equal [BEFORE, { unresolved: "missing routes" }], written("routes", text: BEFORE, files: APP, report: CONTROLLERS, root:, sources: SOURCES, seen: SEEN)
    end
  end

  def test_what_the_conformance_could_not_draw_stops_it_with_the_reason
    application do |root|
      reason = "the draw block names Category, which needs the booted app"
      assert_equal [BEFORE, { unresolved: reason }],
        written("routes", text: BEFORE, files: APP, report: CONTROLLERS, root:, sources: SOURCES, seen: { "unresolved" => reason })
    end
  end
  # The parts that only some applications reach: each is written where the
  # application reaches it and the lock holds its lines, and left out where
  # the lock does not.
  def test_a_part_is_written_only_where_its_lines_stand
    files = APP.merge("app/helpers/parcels_helper.rb" => "module ParcelsHelper\nend\n",
      "test/test_helper.rb" => "require \"rails/test_help\"\n",
      "app/models/user.rb" => "class User < ApplicationRecord\n  def to_param = name\nend\n")
    report = CONTROLLERS.merge(models: [{ owner: "Parcel", columns: [] }, { owner: "User", columns: [] }])
    parts = %i[default_parameter test_case_routes view_routes]
    application do |root|
      text, standing = written("routes", text: BEFORE, files:, report:, root:, sources: SOURCES, parts:, seen: SEEN)
      assert_equal [true, false, true, [{ owner: "Parcel" }]], standing.values_at(:test_case, :system_test, :view, :default_parameters)
      assert_includes text, "class ::ActionController::TestCase\n  def parcel_path:"
      assert_includes text, "class ::ActionView::Base\n  def parcel_path:"
      assert_includes text, "class ::Parcel\n  def to_param: () -> ::String?\nend\n"
      text, bare = written("routes", text: BEFORE, files:, report:, root:, sources: SOURCES, seen: SEEN)
      assert_equal [false, false, false, []], bare.values_at(:test_case, :system_test, :view, :default_parameters)
      refute_includes text, "ActionView::Base"
    end
  end
end
