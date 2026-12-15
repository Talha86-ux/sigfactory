# frozen_string_literal: true

# The saved world on made-up signatures of a stamp and a parcel: which
# readers it writes anew, which it leaves with the reason, the type it
# gives a record that may not be saved yet, and how the errors of the
# checker runs fall into the groups.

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

  def test_the_errors_that_only_the_unsaved_type_gives_are_named
    stays = error("app/stamp.rb", 3)
    in_a_callback = error("app/stamp.rb", 7)
    passes = error("app/stamp.rb", 9)
    groups = Contracts::SavedWorld.groups([stays, in_a_callback, passes], [stays, in_a_callback], [stays])
    assert_equal [[stays, in_a_callback], [passes], [in_a_callback], []], groups.values_at(:first, :second, :unsaved, :uncovered)
    refute Contracts::SavedWorld.groups([stays], [stays]).key?(:unsaved)
  end

  # A stamp, a rare stamp below it with a reader of its own, a plain
  # stamp below it with none, and models whose `new` the text does not
  # settle.
  OFFICE = <<~RBS
    class ::Record
      def initialize: (?::Hash[::Symbol, untyped] attributes) ?{ (instance) -> void } -> void
                    | (::Symbol) -> void
    end
    module ::Glued
      def initialize: () -> void
    end
    module ::Weighed
    end
    class ::Stamp < ::Record
      include ::Weighed
      def ink: () -> ::String?
      def sent_at: () -> (#{TIME} | nil)
      def price: () -> ::Integer?
    end
    class ::Stamp::Rare < ::Stamp
      def year: () -> ::Integer?
    end
    class ::Stamp::Plain < ::Stamp
    end
    class ::Parcel < ::Record
      def stamp: () -> ::Stamp?
      def self.new: (::Integer) -> ::Parcel
    end
    class ::Letter < ::Record
      include ::Glued
      def stamp: () -> ::Stamp?
    end
    class ::Postcard < ::Record
      include ::Comparable
      def stamp: () -> ::Stamp?
    end
    class ::Ticket < ::Booklet
      def stamp: () -> ::Stamp?
    end
    class ::Label < ::Record
      def stamp: () -> ::Stamp?
      interface _Unsaved
      end
    end
    class ::Seal
      def stamp: () -> ::Stamp?
    end
  RBS

  def office
    stamp = %w[::Parcel ::Letter ::Postcard ::Ticket ::Label ::Seal].map { reader(_1, "stamp", "::Stamp?", "::Stamp") }
    readers = [reader("::Stamp", "ink", "::String?", "::String"), reader("::Stamp", "sent_at", "#{TIME} | nil", TIME),
               reader("::Stamp::Rare", "year", "::Integer?", "::Integer"), *stamp]
    world = Contracts::SavedWorld.of(OFFICE, readers)
    assert_empty world.left
    [world, Contracts::SavedWorld.unsaved(world)]
  end

  def test_a_model_gets_an_interface_with_its_readers_as_they_were_written
    world, form = office
    assert form.text.start_with?(world.text)
    added = form.text.delete_prefix(world.text)
    assert_includes added, <<~RBS
      interface ::Stamp::_Unsaved
        def ink: () -> ::String?
        def sent_at: () -> (#{TIME} | nil)
      end
      interface ::Stamp::Rare::_Unsaved
        include ::Stamp::_Unsaved
        def year: () -> ::Integer?
      end
    RBS
    assert_equal %w[::Stamp ::Stamp::Rare ::Parcel ::Letter ::Postcard ::Ticket ::Seal], form.owners
    # The class itself holds what a saved record gives.
    assert_includes form.text, "  def ink: () -> ::String
  "
  end

  def test_new_takes_what_initialize_takes_and_gives_the_unsaved_type
    _, form = office
    assert_equal %w[::Stamp ::Stamp::Rare], form.constructed
    assert_includes form.text, <<~RBS
      class ::Stamp
        def self.new: (?::Hash[::Symbol, untyped] attributes) ?{ (instance) -> void } -> (instance & ::Stamp::_Unsaved)
                      | (::Symbol) -> (instance & ::Stamp::_Unsaved)
      end
      class ::Stamp::Rare
        def self.new: (?::Hash[::Symbol, untyped] attributes) ?{ (instance) -> void } -> (instance & ::Stamp::Rare::_Unsaved)
                      | (::Symbol) -> (instance & ::Stamp::Rare::_Unsaved)
      end
    RBS
  end

  def test_a_model_whose_new_the_text_does_not_settle_keeps_it_with_the_reason
    _, form = office
    assert_equal({
      "::Label" => "the signatures declare ::Label::_Unsaved",
      "::Parcel" => "new: ::Parcel declares new",
      "::Letter" => "new: ::Glued, mixed into ::Letter, declares initialize",
      "::Postcard" => "new: ::Postcard mixes in ::Comparable, which is declared outside the signatures",
      "::Ticket" => "new: ::Booklet is declared outside the signatures",
      "::Seal" => "new: no class above ::Seal declares initialize"
    }, form.left.to_h { [_1[:owner], _1[:left]] })
    refute_includes form.text, "::Parcel::_Unsaved)"
  end

  def test_a_class_takes_the_unsaved_type_of_the_nearest_class_that_has_one
    _, form = office
    assert_equal "::Stamp & ::Stamp::_Unsaved", form.type_of("::Stamp")
    assert_equal "::Stamp::Rare & ::Stamp::Rare::_Unsaved", form.type_of("::Stamp::Rare")
    assert_equal "::Stamp::Plain & ::Stamp::_Unsaved", form.type_of("::Stamp::Plain")
    assert_nil form.type_of("::Record")
    assert_nil form.type_of("::Label")
    assert_nil form.type_of("::Nowhere")
  end

  def test_no_reader_gives_no_unsaved_type
    form = Contracts::SavedWorld.unsaved(Contracts::SavedWorld.of(OFFICE, []))
    assert_equal [OFFICE, [], [], []], [form.text, form.owners, form.constructed, form.left]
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

  # Whatever the classes and the readers: the second text adds to the
  # saved world and changes none of it, each model with a reader written
  # anew has an interface with exactly those readers as they were
  # written, its `new` gives that interface, and a class reads as the
  # interface of the nearest class at or above it that has one.
  def test_the_unsaved_type_holds_each_reader_as_it_was_written
    saved = { "::String?" => "::String", "::Integer?" => "::Integer", "bool?" => "bool", "(#{TIME} | nil)" => TIME }
    owners = %w[::Stamp ::Parcel ::Letter ::Card]
    names = %w[ink price glued? sent_at]
    Hegel.test(test_cases: 60, database: nil) do |tc|
      above = owners.each_with_index.to_h { |owner, index| [owner, tc.draw(sampled_from(["::Record", *owners.first(index)]))] }
      declared = owners.to_h { |owner| [owner, names.to_h { [_1, tc.draw(sampled_from(saved.keys))] }] }
      text = "class ::Record\n  def initialize: (?untyped) -> void\nend\n" + owners.map do |owner|
        "class #{owner} < #{above.fetch(owner)}\n#{declared.fetch(owner).map { "  def #{_1}: () -> #{_2}\n" }.join}end\n"
      end.join
      readers = tc.draw(arrays(sampled_from(owners.product(names)), unique: true)).map do |owner, name|
        written = declared.fetch(owner).fetch(name)
        reader(owner, name, RBS::Parser.parse_type(written).to_s, saved.fetch(written))
      end
      world = Contracts::SavedWorld.of(text, readers)
      form = Contracts::SavedWorld.unsaved(world)
      assert form.text.start_with?(world.text)
      holders = readers.map { _1[:owner] }.uniq
      assert_equal [holders, holders, []], [form.owners, form.constructed, form.left]
      interfaces = RBS::Parser.parse_signature(form.text).last.grep(RBS::AST::Declarations::Interface).to_h { [_1.name.to_s, _1] }
      assert_equal holders.map { "#{_1}::_Unsaved" }, interfaces.keys
      nearest = ->(owner) { owner && (holders.include?(owner) ? owner : nearest.(above[owner])) }
      holders.each do |owner|
        interface = interfaces.fetch("#{owner}::_Unsaved")
        written = interface.members.grep(RBS::AST::Members::MethodDefinition).to_h { [_1.name.to_s, _1.overloads.first.method_type.type.return_type.to_s] }
        assert_equal readers.select { _1[:owner] == owner }.to_h { [_1[:reader], _1[:written]] }, written
        included = interface.members.grep(RBS::AST::Members::Include).map { _1.name.to_s }
        assert_equal [nearest.(above.fetch(owner))].compact.map { "#{_1}::_Unsaved" }, included
        assert_includes form.text, "class #{owner}\n  def self.new: (?untyped) -> (instance & #{owner}::_Unsaved)\nend\n"
      end
      owners.each do |owner|
        holder = nearest.(owner)
        holder ? assert_equal("#{owner} & #{holder}::_Unsaved", form.type_of(owner)) : assert_nil(form.type_of(owner))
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
