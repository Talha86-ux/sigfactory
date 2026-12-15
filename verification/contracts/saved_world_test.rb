# frozen_string_literal: true

# The saved world on made-up signatures of a stamp and a parcel: which
# readers it writes anew, which it leaves with the reason, and how the
# errors of two checker runs fall into the two groups.

require "minitest/autorun"
require "hegel"
require_relative "saved_world"

class SavedWorldTest < Minitest::Test
  include Hegel::Syntax::Methods

  TIME = "::Time | ::ActiveSupport::TimeWithZone"

  SIGNATURES = <<~RBS
    class ::Stamp
      def ink: () -> ::String?
      def price: () -> ::Integer?
      def sent_at: () -> (#{TIME} | nil)
      def glued?: () -> bool?
      def weight: () -> ::Float?
      def label: (::Symbol) -> ::String?
      def note: () -> ::String?
              | (::Integer) -> ::String
    end
    module ::Post
      class Parcel
        def stamp: () -> ::Stamp?
        def self.stamp: () -> ::Stamp?
      end
    end
    class ::Stamp
      def glued?: () -> bool?
    end
  RBS

  def reader(owner, name, written, gives) = { owner:, reader: name, written:, gives:, because: "a fact" }

  def test_each_reader_is_written_as_a_saved_record_gives_it
    readers = [reader("::Stamp", "ink", "::String?", "::String"), reader("::Stamp", "sent_at", "#{TIME} | nil", TIME),
               reader("::Post::Parcel", "stamp", "::Stamp?", "::Stamp")]
    world = Contracts::SavedWorld.of(SIGNATURES, readers)
    expected = SIGNATURES.sub("def ink: () -> ::String?", "def ink: () -> ::String")
      .sub("def sent_at: () -> (#{TIME} | nil)", "def sent_at: () -> (#{TIME})")
      .sub("def stamp: () -> ::Stamp?\n", "def stamp: () -> ::Stamp\n")
    assert_equal expected, world.text
    assert_equal [readers, []], [world.written, world.left]
    # The singleton method of the same name keeps its nil.
    assert_includes world.text, "def self.stamp: () -> ::Stamp?"
  end

  def test_a_union_in_the_place_of_another_type_brings_its_parentheses
    world = Contracts::SavedWorld.of("class ::Stamp\n  def owner: () -> (::Clerk | ::Sender)?\nend\n",
      [reader("::Stamp", "owner", "(::Clerk | ::Sender)?", "::Clerk | ::Sender")])
    assert_equal "class ::Stamp\n  def owner: () -> (::Clerk | ::Sender)\nend\n", world.text
  end

  def test_a_reader_that_the_signatures_say_more_about_is_left_with_the_reason
    readers = [reader("::Stamp", "ink", "::String?", "::String"), reader("::Stamp", "colour", "::String?", "::String"),
               reader("::Stamp", "glued?", "bool?", "bool"), reader("::Stamp", "label", "::String?", "::String"),
               reader("::Stamp", "note", "::String?", "::String"), reader("::Stamp", "weight", "::Integer?", "::Integer")]
    world = Contracts::SavedWorld.of(SIGNATURES, readers)
    assert_equal SIGNATURES.sub("def ink: () -> ::String?", "def ink: () -> ::String"), world.text
    assert_equal %w[ink], world.written.map { _1[:reader] }
    assert_equal({ "colour" => "no reader is declared", "glued?" => "the reader is declared 2 times",
                   "label" => "the reader takes a parameter or has more than one overload",
                   "note" => "the reader takes a parameter or has more than one overload",
                   "weight" => "the reader is written as ::Float?" }, world.left.to_h { [_1[:reader], _1[:left]] })
  end

  def test_no_reader_gives_the_signatures_as_they_are
    world = Contracts::SavedWorld.of(SIGNATURES, [])
    assert_same SIGNATURES, world.text
    assert_equal [[], []], [world.written, world.left]
  end

  def error(path, line, id = "Ruby::NoMethod", severity = "error") = { path:, line:, column: 2, id:, severity:, message: "refused" }

  def test_the_errors_of_two_runs_fall_into_two_groups
    stays = error("app/stamp.rb", 3)
    only_nil = error("app/stamp.rb", 7)
    hidden = error("app/stamp.rb", 7, "Ruby::ArgumentTypeMismatch")
    warning = error("app/parcel.rb", 1, "Ruby::UnknownConstant", "warning")
    groups = Contracts::SavedWorld.groups([stays, only_nil, warning, stays], [stays.merge(message: "refused in other words"), hidden, warning])
    assert_equal [stays.merge(message: "refused in other words"), hidden], groups[:first]
    assert_equal [only_nil], groups[:second]
    assert_equal [hidden], groups[:uncovered]
  end

  # Whatever the signatures and the readers: the saved world is a
  # signature text, each reader is written anew or left with a reason,
  # a reader written anew gives what the contract said, and every other
  # method reads as before.
  def test_only_the_named_readers_change
    types = ["::String?", "::Integer?", "bool?", "(#{TIME} | nil)", "::String", "(::Clerk | ::Sender)?"]
    saved = { "::String?" => "::String", "::Integer?" => "::Integer", "bool?" => "bool", "(#{TIME} | nil)" => TIME, "::String" => "::Symbol", "(::Clerk | ::Sender)?" => "::Clerk | ::Sender" }
    names = %w[ink price glued? sent_at owner]
    Hegel.test(test_cases: 60, database: nil) do |tc|
      declared = %w[::Stamp ::Parcel].to_h do |owner|
        [owner, names.to_h { |name| [name, tc.draw(arrays(sampled_from(types.product([true, false])), max_size: 2))] }]
      end
      text = declared.map do |owner, methods|
        lines = methods.flat_map { |name, forms| forms.map { |type, plain| "  def #{name}: (#{plain ? '' : '::Symbol'}) -> #{type}\n" } }
        "class #{owner}\n#{lines.join}end\n"
      end.join
      readers = tc.draw(arrays(sampled_from(declared.keys.product(names)), unique: true)).map do |owner, name|
        written = tc.draw(sampled_from(types))
        reader(owner, name, RBS::Parser.parse_type(written).to_s, saved.fetch(written))
      end
      world = Contracts::SavedWorld.of(text, readers)
      assert_equal readers, (world.written + world.left).sort_by { readers.index(_1) }
      assert(world.left.all? { _1[:left] })
      anew = world.written.to_h { [[_1[:owner], _1[:reader]], RBS::Parser.parse_type(_1[:gives]).to_s] }
      before, after = [text, world.text].map { methods(_1) }
      assert_equal before.keys, after.keys
      before.each do |place, type|
        owner, name, = place
        assert_equal anew.fetch([owner, name], type), after.fetch(place)
      end
    end
  end

  # Each method of a signature text by its owner, name, and position,
  # with its return type.
  def methods(text)
    RBS::Parser.parse_signature(text).last.flat_map do |declaration|
      declaration.members.each_with_index.map { |member, index| [[declaration.name.to_s, member.name.to_s, index], member.overloads.first.method_type.type.return_type.to_s] }
    end.to_h
  end
end
