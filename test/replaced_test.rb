# frozen_string_literal: true

require "test_helper"
require "sigfactory/replaced"

# Which writes of an instance variable store a nil that a later
# `@x ||= v` replaces before anything reads it, on a made-up parcels
# controller: the plain case, and each thing between the writes, or in
# v, that can read the variable while it is nil.
class ReplacedTest < Minitest::Test
  PARCELS = <<~RUBY
    class ParcelsController < ApplicationController
      def create
        @parcel = Parcel.where(code: params[:code]).first unless params[:code].blank?
        @parcel ||= Parcel.new(parcel_params)
        @parcel.save
      end

      def update
        @parcel = Parcel.where(code: params[:code]).first
        log_parcel
        @parcel ||= Parcel.new
      end

      def weigh
        @parcel = Parcel.where(code: params[:code]).first
        @parcel ||= Parcel.new(yield)
      end

      def label
        @parcel = Parcel.where(code: params[:code]).first
        @parcel ||= Parcel.new(render_to_string(:label))
      end

      def ship
        @parcel = Parcel.where(code: params[:code]).first
        @parcel ||= Parcel.new(owner: self)
      end

      def track
        @parcel = Parcel.where(code: params[:code]).first
        @parcel.touch
        @parcel ||= Parcel.new
      end

      private

      def parcel_params = params.require(:parcel).permit(:code)

      def log_parcel = logger.info(@parcel.inspect)
    end
  RUBY

  FILES = { "app/controllers/parcels_controller.rb" => PARCELS }.freeze

  def test_a_nil_the_next_line_replaces_is_left_out
    assert_includes found, ["app/controllers/parcels_controller.rb", 3, "@parcel"]
  end

  def test_what_can_read_the_variable_in_between_keeps_the_nil
    # A method that reads it, yield, a render, self as a value, a read.
    %w[update weigh label ship track].each do |action|
      line = PARCELS.lines.index { _1.include?("def #{action}") } + 2
      refute_includes found, ["app/controllers/parcels_controller.rb", line, "@parcel"], action
    end
  end

  def test_a_controller_that_runs_code_after_a_raise_keeps_the_nil
    assert_empty found(after_raise: true)
  end

  def test_a_class_that_is_no_controller_keeps_the_nil
    assert_empty Sigfactory::Replaced.writes(Sigfactory::Assigned::Code.new(FILES), [])
  end

  def test_applied_takes_nil_out_of_a_replaced_write_and_drops_one_of_nil_alone
    write = ->(line, type) { Sigfactory::Results::Assignment.new(path: "a.rb", line:, owner: "::A", name: "@x", type:, within: "m", singleton: false) }
    applied = Sigfactory::Replaced.applied([write.(1, "::Parcel | nil"), write.(2, "nil"), write.(3, "::Parcel | nil")], Set[["a.rb", 1, "@x"], ["a.rb", 2, "@x"]])
    assert_equal [[1, "::Parcel"], [3, "::Parcel | nil"]], applied.map { [_1.line, _1.type] }
  end

  private

  def found(after_raise: false)
    path = FILES.keys.first
    lines = PARCELS.lines
    defined = %w[create update weigh label ship track parcel_params log_parcel].to_h do |name|
      line = lines.index { _1.match?(/^\s*def #{name}\b/) } + 1
      [name, Sigfactory::Facts::Place.new(path:, line:)]
    end
    controller = Sigfactory::Facts::Controller.new(name: "::ParcelsController", actions: %w[create update weigh label ship track], callbacks: [], defined:, after_raise:)
    Sigfactory::Replaced.writes(Sigfactory::Assigned::Code.new(FILES), [controller])
  end
end
