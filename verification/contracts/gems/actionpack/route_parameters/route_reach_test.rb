# frozen_string_literal: true

# Which reads of params[:key] the reach holds, on made-up controllers: a
# read in an action, in a filter, in a helper method, behind a self call,
# and the ways a read stays wide.

require "minitest/autorun"
require_relative "route_reach"

class RouteReachTest < Minitest::Test
  PARCELS = <<~RUBY
    class ParcelsController < ApplicationController
      before_action :load_parcel, only: [:show, :edit]

      def index
        @parcels = params[:page]
      end

      def show
        @code = params[:id]
        stamp
      end

      def edit = nil

      private

      def load_parcel
        @parcel = params[:id]
      end

      def stamp
        params[:stamp_id]
      end
    end
  RUBY

  APPLICATION = <<~RUBY
    class ApplicationController < ActionController::Base
      helper_method :current_depot

      def current_depot
        params[:depot_id]
      end
    end
  RUBY

  def route(action, *required, klass: "ParcelsController") = { "class" => klass, "action" => action, "required" => required.sort }

  ROUTES = [["index"], ["show", "id", "stamp_id"], ["edit", "id"]].freeze

  def observed(routes: ROUTES.map { route(*_1) }, classes: nil, hooks: {}, **more)
    classes ||= {
      "ParcelsController" => { "ancestors" => %w[ParcelsController ApplicationController], "modules" => [], "wrapper" => nil }
    }
    { "routes" => routes, "dynamic" => false, "blocks" => 0, "classes" => classes, "hooks" => hooks }.merge(more.transform_keys(&:to_s))
  end

  VIEWS = { "names" => [], "dynamic" => false }.freeze

  def reads(files = { "app/controllers/parcels_controller.rb" => PARCELS,
    "app/controllers/application_controller.rb" => APPLICATION }, seen: observed, views: VIEWS)
    summary = Contracts::RouteReach.summary(files)
    Contracts::RouteReach.held(summary, seen, views).transform_values { |list| list.to_h { [[_1["method"], _1["key"]], _1["reason"]] } }
  end

  def test_an_action_and_a_filter_hold_where_every_route_they_run_on_gives_the_key
    held = reads.fetch("ParcelsController")
    assert_nil held.fetch(%w[show id])
    assert_nil held.fetch(%w[load_parcel id])
    assert_equal "ParcelsController#index has a route with no :page segment", held.fetch(%w[index page])
  end

  def test_a_self_call_reaches_the_method_it_names
    assert_nil reads.fetch("ParcelsController").fetch(%w[stamp stamp_id])
  end

  def test_a_filter_with_no_only_runs_on_every_action
    held = reads({ "app/controllers/parcels_controller.rb" => PARCELS.sub(", only: [:show, :edit]", "") })
    assert_equal "ParcelsController#index has a route with no :id segment", held.fetch("ParcelsController").fetch(%w[load_parcel id])
  end

  def test_a_helper_method_runs_on_every_action_of_each_class_below
    held = reads(seen: observed(routes: ROUTES.map { route(*_1) } + [route("show", "depot_id", "id")]))
    assert_equal "ParcelsController#edit has a route with no :depot_id segment", held.fetch("ApplicationController").fetch(%w[current_depot depot_id])
  end

  def test_a_method_no_route_reaches_stays_wide
    held = reads(seen: observed(routes: [route("index")]))
    assert_equal "no route reaches show", held.fetch("ParcelsController").fetch(%w[show id])
  end

  def test_a_symbol_that_names_a_template_runs_no_method
    rendered = PARCELS.sub("def edit = nil", "def edit = render(:show, status: :ok)")
    assert_nil reads({ "app/controllers/parcels_controller.rb" => rendered }).fetch("ParcelsController").fetch(%w[show id])
    keyed = PARCELS.sub("def edit = nil", "def edit = [params[:show], { show: 1 }]")
    assert_nil reads({ "app/controllers/parcels_controller.rb" => keyed }).fetch("ParcelsController").fetch(%w[show id])
    called = PARCELS.sub("def edit = nil", "def edit = render(json: method(:stamp).call)")
    held = reads({ "app/controllers/parcels_controller.rb" => called }).fetch("ParcelsController")
    assert_equal "ParcelsController#edit has a route with no :stamp_id segment", held.fetch(%w[stamp stamp_id])
  end

  def test_a_hook_runs_on_every_action
    seen = observed(hooks: { "ParcelsController" => ["stamp"] })
    assert_equal "ParcelsController#edit has a route with no :stamp_id segment",
      reads(seen:).fetch("ParcelsController").fetch(%w[stamp stamp_id])
  end

  def test_a_name_a_view_calls_on_its_controller_runs_on_every_action
    views = { "names" => ["stamp"], "dynamic" => false }
    refute_nil reads(views:).fetch("ParcelsController").fetch(%w[stamp stamp_id])
  end

  def test_a_write_of_params_keeps_every_read_of_the_key_wide
    written = PARCELS.sub("def edit = nil", "def edit = params[:id] = 'x'")
    held = reads({ "app/controllers/parcels_controller.rb" => written }).fetch("ParcelsController")
    assert_equal "ParcelsController writes params", held.fetch(%w[show id])
    assert_nil held.fetch(%w[stamp stamp_id])
  end

  def test_a_send_with_a_name_the_text_does_not_give_keeps_the_reads_wide
    sent = PARCELS.sub("def edit = nil", "def edit = send(params[:step])")
    held = reads({ "app/controllers/parcels_controller.rb" => sent }).fetch("ParcelsController")
    assert_equal "ParcelsController calls a method by a name its text does not give", held.fetch(%w[show id])
  end

  def test_a_wrapper_key_stays_wide
    classes = { "ParcelsController" => { "ancestors" => %w[ParcelsController], "modules" => [], "wrapper" => "id" } }
    assert_equal "ParcelsController wraps the parameters in :id", reads(seen: observed(classes:)).fetch("ParcelsController").fetch(%w[show id])
  end

  def test_a_module_the_contract_does_not_read_keeps_the_reads_wide
    classes = { "ParcelsController" => { "ancestors" => %w[ParcelsController], "modules" => ["Tracking"], "wrapper" => nil } }
    assert_equal "ParcelsController includes Tracking, which the contract does not read",
      reads(seen: observed(classes:)).fetch("ParcelsController").fetch(%w[show id])
  end

  def test_a_module_that_is_read_names_its_calls_for_every_action
    tracking = "module Tracking\n  extend ActiveSupport::Concern\n  included { before_action :stamp }\nend\n"
    classes = { "ParcelsController" => { "ancestors" => %w[ParcelsController], "modules" => ["Tracking"], "wrapper" => nil } }
    held = reads({ "app/controllers/parcels_controller.rb" => PARCELS, "app/controllers/concerns/tracking.rb" => tracking },
      seen: observed(classes:)).fetch("ParcelsController")
    assert_equal "ParcelsController#edit has a route with no :stamp_id segment", held.fetch(%w[stamp stamp_id])
    assert_nil held.fetch(%w[show id])
  end

  def test_a_route_that_takes_its_controller_from_the_path_keeps_every_read_wide
    assert_equal "a route takes its controller or its action from the path",
      reads(seen: observed(dynamic: true)).fetch("ParcelsController").fetch(%w[show id])
  end

  def test_a_gem_controller_below_the_application_runs_its_filters_and_helpers
    classes = observed["classes"].merge("Depot::SessionsController" => { "ancestors" => %w[ApplicationController], "modules" => [], "wrapper" => nil })
    routes = ROUTES.map { route(*_1) } + [route("new", klass: "Depot::SessionsController")] + [route("index", "depot_id")]
    held = reads(seen: observed(routes:, classes:)).fetch("ApplicationController")
    assert_equal "Depot::SessionsController#new has a route with no :depot_id segment", held.fetch(%w[current_depot depot_id])
  end

  def test_a_key_is_typed_on_a_class_only_where_each_class_that_keeps_its_params_holds_it
    held = { "ApplicationController" => [{ "key" => "id", "reason" => nil }],
             "ParcelsController" => [{ "key" => "id", "reason" => "ParcelsController#index has a route with no :id segment" }],
             "DepotsController" => [{ "key" => "id", "reason" => nil }, { "key" => "code", "reason" => nil }] }
    parents = { "ApplicationController" => "ActionController::Base", "ParcelsController" => "ApplicationController",
                "DepotsController" => "ApplicationController" }
    typed = Contracts::RouteReach.typed(held, parents, parents.keys)
    # The parcels' read of :id keeps the application's params from typing
    # it; the depots type their own keys.
    assert_equal({ "DepotsController" => %w[code id] }, typed)
    assert_equal "DepotsController", Contracts::RouteReach.holder("DepotsController", typed, parents)
    assert_nil Contracts::RouteReach.holder("ParcelsController", typed, parents)
  end
end
