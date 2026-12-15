# frozen_string_literal: true

require "test_helper"
require "sigfactory/assigned"

# Whether each read of an instance variable is reached only after a
# write, on a made-up parcels controller, a subclass of it, a courier
# class, and a concern: a write earlier in the same action, a
# before_action that writes on every path that goes on, a private method
# the class calls after a write, initialize, and each case the text does
# not settle.
class AssignedTest < Minitest::Test
  APPLICATION = <<~RUBY
    class ApplicationController < ActionController::Base
      before_action :find_courier

      private

      def find_courier
        @courier = Courier.first
      end
    end
  RUBY

  PARCELS = <<~RUBY
    class ParcelsController < ApplicationController
      before_action :find_parcel, only: [:show, :update, :destroy]
      before_action :find_label, if: :labelled?
      helper_method :weight_text

      def index
        @parcels = Parcel.all
        @parcels.size
        @courier.name
      end

      def show
        weigh
        @label.upcase
      end

      def update = @parcel.update(weight: 1)
      def destroy = @parcel.destroy
      def new = @draft.title

      def report
        @total = 0
        [1, 2].each { @total += _1 }
        @total
      end

      private

      def find_parcel
        if params[:id]
          @parcel = Parcel.find(params[:id])
        else
          redirect_to root_path
        end
      end

      def find_label
        @label = "parcel"
      end

      def labelled? = true

      def weigh = @parcel.weight
      def weight_text = @parcel.weight.to_s

      def draft
        @draft = Parcel.new
      end
    end
  RUBY

  RETURNS = <<~RUBY
    class ReturnsController < ParcelsController
      def show = @parcel.weight
    end
  RUBY

  COURIER = <<~RUBY
    class Courier
      def initialize
        @route = []
      end

      def route = @route

      def stops
        @stops ||= []
        @stops.size
      end

      def leg = @leg

      def plan
        @leg = 1
      end
    end
  RUBY

  STAMPED = <<~RUBY
    module Stamped
      def stamp = @stamp
    end
  RUBY

  DEPOT = <<~RUBY
    class Depot
      def stamp
        @stamp = 1
      end
    end
  RUBY

  FILES = {
    "app/controllers/application_controller.rb" => APPLICATION,
    "app/controllers/parcels_controller.rb" => PARCELS,
    "app/controllers/returns_controller.rb" => RETURNS,
    "app/models/courier.rb" => COURIER,
    "app/models/concerns/stamped.rb" => STAMPED,
    "app/models/depot.rb" => DEPOT
  }.freeze

  ACTIONS = %w[destroy index new report show update].freeze

  # Each name where Ruby's source_location would put it: the line of its
  # def, in the first of the files that defines it.
  def place(files, path, name)
    line = files.fetch(path).lines.index { _1.match?(/\A\s*def #{Regexp.escape(name)}(\b|\z| |\()/) } or raise "no def #{name} in #{path}"
    Sigfactory::Facts::Place.new(path:, line: line + 1)
  end

  def defined(files, names)
    names.filter_map do |name|
      path = files.keys.find { files.fetch(_1).match?(/^\s*def #{Regexp.escape(name)}(\b|\z| |\()/) } or next
      [name, place(files, path, name)]
    end.to_h
  end

  def callback(method, only: nil, except: [], conditional: false)
    Sigfactory::Facts::ActionCallback.new(method:, only:, except:, conditional:)
  end

  def parcels_callbacks
    [callback("find_courier"), callback("find_parcel", only: %w[destroy show update]), callback("find_label", conditional: true)]
  end

  def controllers(files = PLAIN, parcels: parcels_callbacks)
    methods = ACTIONS + %w[find_courier find_parcel find_label labelled? weigh weight_text draft]
    parcels_place = defined(files, methods)
    returns_place = parcels_place.merge("show" => place(files, "app/controllers/returns_controller.rb", "show"))
    [
      Sigfactory::Facts::Controller.new(name: "::ApplicationController", actions: [], callbacks: [callback("find_courier")], defined: defined(files, %w[find_courier])),
      Sigfactory::Facts::Controller.new(name: "::ParcelsController", actions: ACTIONS, callbacks: parcels, defined: parcels_place),
      Sigfactory::Facts::Controller.new(name: "::ReturnsController", actions: ACTIONS, callbacks: parcels, defined: returns_place)
    ]
  end

  # The parcels controller without the helper method, so no symbol names
  # a method that reads the parcel and no private method goes uncalled.
  PLAIN = FILES.merge("app/controllers/parcels_controller.rb" => PARCELS.sub("  helper_method :weight_text\n", "").sub("  def weight_text = @parcel.weight.to_s\n", "")).freeze

  def verdicts(files: PLAIN, controllers: self.controllers(files))
    Sigfactory::Assigned.variables(files, controllers).to_h { ["#{_1.owner} #{_1.name}", _1] }
  end

  def test_a_write_earlier_in_the_same_action_settles_the_reads_after_it
    assert verdicts.fetch("::ParcelsController @parcels").settled?
  end

  def test_a_before_action_that_writes_on_every_path_that_goes_on_settles_the_actions_it_runs_for
    found = verdicts
    assert found.fetch("::ApplicationController @courier").settled?
    assert found.fetch("::ParcelsController @parcel").settled?
  end

  def test_an_action_the_callback_does_not_run_for_keeps_nil
    found = verdicts(controllers: controllers(PLAIN, parcels: parcels_callbacks.map { _1.method == "find_parcel" ? _1.with(only: %w[show update]) : _1 }))
    parcel = found.fetch("::ParcelsController @parcel")
    refute parcel.settled?
    assert_equal ["app/controllers/parcels_controller.rb", 17], [parcel.path, parcel.line]
    assert_equal "::ParcelsController#destroy is an action that no before_action writes it for", parcel.reason
  end

  def test_a_callback_another_condition_decides_settles_nothing
    label = verdicts.fetch("::ParcelsController @label")
    refute label.settled?
    assert_equal 13, label.line
  end

  def test_a_private_method_counts_where_every_call_of_it_follows_a_write
    assert verdicts.fetch("::ParcelsController @parcel").settled?
    files = PLAIN.merge("app/controllers/parcels_controller.rb" => PLAIN.fetch("app/controllers/parcels_controller.rb").sub("    weigh\n", "    @label.upcase\n"))
    parcel = verdicts(files:).fetch("::ParcelsController @parcel")
    refute parcel.settled?
    assert_equal "::ParcelsController#weigh is called before a write, or nothing in the class calls it", parcel.reason
  end

  def test_a_method_a_symbol_names_can_run_before_a_write
    parcel = verdicts(files: FILES).fetch("::ParcelsController @parcel")
    refute parcel.settled?
    assert_equal "::ParcelsController#weight_text is named by a symbol, so Rails or a send can run it before a write", parcel.reason
  end

  def test_a_private_method_called_before_the_write_keeps_nil
    draft = verdicts.fetch("::ParcelsController @draft")
    refute draft.settled?
    assert_equal "::ParcelsController#new is an action that no before_action writes it for", draft.reason
  end

  def test_a_subclass_reads_the_variable_too
    found = verdicts(controllers: controllers(PLAIN).map { _1.name == "::ReturnsController" ? _1.with(callbacks: [callback("find_courier"), callback("find_parcel", only: %w[destroy update])]) : _1 })
    parcel = found.fetch("::ParcelsController @parcel")
    refute parcel.settled?
    assert_equal ["app/controllers/returns_controller.rb", 2], [parcel.path, parcel.line]
  end

  def test_a_plain_class_needs_a_write_on_every_path_through_initialize
    text = <<~RUBY
      class Basket
        def initialize(empty)
          @count = 0
          @label ||= "new"
          return if empty
          @item = "plum"
        end

        def fill = @price = 3
      end
    RUBY
    variables = Sigfactory::Assigned.variables({ "lib/basket.rb" => text }, [], plain: true)
    assert_equal ["@count"], variables.select(&:settled?).map(&:name)
  end

  def test_initialize_settles_a_read_but_a_first_read_by_or_assignment_does_not
    found = verdicts
    assert found.fetch("::Courier @route").settled?
    refute found.fetch("::Courier @stops").settled?
    leg = found.fetch("::Courier @leg")
    refute leg.settled?
    assert_equal "::Courier#leg reads it before a write", leg.reason
  end

  def test_a_write_in_a_block_does_not_count_after_the_block
    total = verdicts.fetch("::ParcelsController @total")
    assert total.settled?
    found = verdicts(files: FILES.merge("app/controllers/parcels_controller.rb" => PARCELS.sub("    @total = 0\n", "")))
    refute found.fetch("::ParcelsController @total").settled?
  end

  def test_a_read_in_a_module_settles_nothing
    stamp = verdicts.fetch("::Depot @stamp")
    refute stamp.settled?
    assert_equal "a module reads it", stamp.reason
  end
end
