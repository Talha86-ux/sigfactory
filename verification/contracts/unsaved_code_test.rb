# frozen_string_literal: true

# The walk of the code that can run before a record's row is written, on
# a made-up parcel model and a concern: a callback method, a callback
# block, a condition, a method reached through two calls, a method in the
# concern, a writer, and a method that nothing reaches. Then the errors
# of the second group that sit in the reached code.

require "minitest/autorun"
require_relative "unsaved_code"

class UnsavedCodeTest < Minitest::Test
  PARCEL = <<~RUBY
    class Parcel < ApplicationRecord
      include Stamped

      validate :weight_known, if: :weighed?
      before_save { tidy_label }

      def weighed? = weight.present?

      def label=(value)
        self.title = shout(value)
      end

      def summary = label.upcase

      private

      def weight_known
        errors.add(:weight, "unknown") unless stamp_text.include?(label)
      end

      def tidy_label = shout(label)

      def shout(text)
        text.upcase
      end
    end
  RUBY

  STAMPED = <<~RUBY
    module Stamped
      def stamp_text = "stamp \#{id}"
    end
  RUBY

  FILES = { "app/models/parcel.rb" => PARCEL, "app/models/concerns/stamped.rb" => STAMPED }.freeze

  # As the booted copy writes them: the gem's callback and the gem's
  # method have no place in the application's code.
  MODEL = {
    "owner" => "Parcel",
    "hooks" => [
      { "chain" => "validate", "kind" => "before", "method" => "validate_associated_records_for_stamps" },
      { "chain" => "validate", "kind" => "before", "method" => "weight_known" },
      { "chain" => "validate", "kind" => "before", "condition" => "if", "method" => "weighed?" },
      { "chain" => "save", "kind" => "before", "path" => "app/models/parcel.rb", "line" => 5 }
    ],
    "defined" => {
      "weighed?" => { "path" => "app/models/parcel.rb", "line" => 7 },
      "label=" => { "path" => "app/models/parcel.rb", "line" => 9 },
      "summary" => { "path" => "app/models/parcel.rb", "line" => 13 },
      "weight_known" => { "path" => "app/models/parcel.rb", "line" => 17 },
      "tidy_label" => { "path" => "app/models/parcel.rb", "line" => 21 },
      "shout" => { "path" => "app/models/parcel.rb", "line" => 23 },
      "stamp_text" => { "path" => "app/models/concerns/stamped.rb", "line" => 2 }
    }
  }.freeze

  def reached = Contracts::UnsavedCode.reached(FILES, [MODEL])

  def test_it_reaches_each_kind_of_root_and_what_they_call_on_self
    rows = reached.map { [_1.path, _1.first, _1.last, _1.through] }
    assert_equal [
      ["app/models/parcel.rb", 17, 19, "validate > weight_known"],
      ["app/models/parcel.rb", 7, 7, "validate if: > weighed?"],
      ["app/models/parcel.rb", 5, 5, "before_save block"],
      ["app/models/parcel.rb", 9, 11, "writer label="],
      ["app/models/concerns/stamped.rb", 2, 2, "validate > weight_known > stamp_text"],
      ["app/models/parcel.rb", 21, 21, "before_save block > tidy_label"],
      ["app/models/parcel.rb", 23, 25, "writer label= > shout"]
    ], rows
    assert(reached.all? { _1.owner == "Parcel" })
  end

  def test_a_method_nothing_reaches_is_left_out
    refute(reached.any? { _1.first == 13 })
  end

  def test_a_root_whose_def_is_not_in_the_text_is_left_out
    model = MODEL.merge("defined" => MODEL.fetch("defined").merge("weight_known" => { "path" => "app/models/parcel.rb", "line" => 3 }))
    refute(Contracts::UnsavedCode.reached(FILES, [model]).any? { _1.through.include?("weight_known") })
  end

  def test_an_error_takes_the_names_of_the_narrowest_reached_code_around_it
    errors = [
      { path: "app/models/parcel.rb", line: 24, id: "Ruby::NoMethod" },
      { path: "app/models/parcel.rb", line: 13, id: "Ruby::NoMethod" },
      { path: "app/models/concerns/stamped.rb", line: 2, id: "Ruby::NoMethod" }
    ]
    assert_equal [
      { path: "app/models/parcel.rb", line: 24, id: "Ruby::NoMethod", through: "writer label= > shout" },
      { path: "app/models/concerns/stamped.rb", line: 2, id: "Ruby::NoMethod", through: "validate > weight_known > stamp_text" }
    ], Contracts::UnsavedCode.within(errors, reached)
  end
end
