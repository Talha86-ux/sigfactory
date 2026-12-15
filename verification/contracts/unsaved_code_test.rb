# frozen_string_literal: true

# The walk of the code that can run before a record's row is written, on
# a made-up parcel model and a concern: a callback method, a callback
# block, a condition, a method reached through two calls, a method in the
# concern, a writer, and a method that nothing reaches. Then the errors
# of the second group that sit in the reached code, and the lines that
# can take a note about self.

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
  def test_a_reached_def_or_block_in_the_models_own_class_takes_a_note_on_its_opening_line
    places, left = Contracts::UnsavedCode.places(FILES, reached)
    assert_equal [
      { owner: "::Parcel", path: "app/models/parcel.rb", line: 17, through: "validate > weight_known" },
      { owner: "::Parcel", path: "app/models/parcel.rb", line: 9, through: "writer label=" },
      { owner: "::Parcel", path: "app/models/parcel.rb", line: 23, through: "writer label= > shout" }
    ], places.map(&:to_h)
    one_line = "the line its parameters end on holds more, or it has no line of its own"
    assert_equal [
      ["app/models/parcel.rb", 7, one_line], ["app/models/parcel.rb", 5, one_line],
      ["app/models/concerns/stamped.rb", 2, "it is written in a module, a singleton class, or another def"],
      ["app/models/parcel.rb", 21, one_line]
    ], left.map { _1.values_at(:path, :first, :left) }
  end

  LEDGER = <<~RUBY
    class Record
      def settle
        total
      end
    end

    module Post
      class Ledger < Record
        validate do
          check
        end

        before_save do |ledger| # keeps the total
          total
        end

        validate -> do
          check
        end

        def check(strict = true,
                  deep: false)
          total
        end

        class << self
          def open
            new
          end
        end
      end
    end
  RUBY

  def at(owner, first, last, through) = Contracts::UnsavedCode::Reached.new(owner:, path: "app/models/ledger.rb", first:, last:, through:)

  def test_the_note_goes_where_the_parameters_end_and_only_where_self_is_the_model
    rows = [at("Post::Ledger", 9, 11, "validate block"), at("Post::Ledger", 13, 15, "before_save block"),
            at("Post::Ledger", 17, 19, "validate block"), at("Post::Ledger", 21, 24, "validate block > check"),
            at("Post::Ledger", 2, 4, "before_save block > settle"), at("Post::Ledger", 27, 29, "open"), at("Post::Ledger", 40, 41, "gone")]
    places, left = Contracts::UnsavedCode.places({ "app/models/ledger.rb" => LEDGER }, rows)
    assert_equal [["::Post::Ledger", 9], ["::Post::Ledger", 17], ["::Post::Ledger", 22]], places.map { [_1.owner, _1.line] }
    assert_equal({
      13 => "the line its parameters end on holds more, or it has no line of its own",
      2 => "it is written in ::Record, where self is more than this model",
      27 => "it is written in a module, a singleton class, or another def",
      40 => "no def and no block spans these lines"
    }, left.to_h { [_1[:first], _1[:left]] })
  end

  def test_code_that_two_models_reach_takes_one_note_where_one_of_them_is_its_class
    rows = [at("Post::Ledger", 2, 4, "before_save block > settle"), at("Record", 2, 4, "validate > settle")]
    places, left = Contracts::UnsavedCode.places({ "app/models/ledger.rb" => LEDGER }, rows)
    assert_equal [{ owner: "::Record", path: "app/models/ledger.rb", line: 2, through: "validate > settle" }], places.map(&:to_h)
    assert_empty left
  end
end
