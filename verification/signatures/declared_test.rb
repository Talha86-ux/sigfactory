# frozen_string_literal: true

require "minitest/autorun"
require "hegel"
require_relative "declared"

class DeclaredTest < Minitest::Test
  include Hegel::Syntax::Methods

  ONCE = <<~RBS
    class ::Sheet < ::Paper
      include ::Folding
      def crease: () -> ::Crease
      def self.cut: (::Integer) -> ::Sheet
      def label: () -> ::String
    end
    interface ::_Stack
      def top: () -> ::Sheet
    end
    ::Sheet::SIZES: ::Array[::Integer]
    type ::Sheet::side = :front | :back
  RBS

  def test_members_in_another_order_and_a_class_opened_twice_declare_the_same
    twice = <<~RBS
      type ::Sheet::side = :front | :back
      class ::Sheet
        def label: () -> ::String
        def self.cut: (::Integer) -> ::Sheet
      end
      ::Sheet::SIZES: ::Array[::Integer]
      interface ::_Stack
        def top: () -> ::Sheet
      end
      class ::Sheet < ::Paper
        include ::Folding
        def crease: () -> ::Crease
      end
    RBS
    assert_empty Declared.difference(ONCE, twice)
    assert_equal Declared.text(ONCE), Declared.text(twice)
  end

  def test_it_gives_each_entry_once_with_its_head_its_mixins_and_its_members_by_name
    assert_equal <<~TEXT, Declared.text(ONCE)
      class ::Sheet
        < ::Paper
        include ::Folding
        def crease: () -> ::Crease
        def self.cut: (::Integer) -> ::Sheet
        def label: () -> ::String
      constant ::Sheet::SIZES
        ::Sheet::SIZES: ::Array[::Integer]
      interface ::_Stack
        def top: () -> ::Sheet
      type ::Sheet::side
        type ::Sheet::side = :front | :back
    TEXT
  end

  def test_a_changed_member_shows_with_both_of_its_lines
    changed = ONCE.sub("def label: () -> ::String", "def label: () -> ::Symbol\n  def fold: () -> void")
    assert_equal({ "class ::Sheet" => { gone: ["def label: () -> ::String"],
      added: ["def fold: () -> void", "def label: () -> ::Symbol"] } }, Declared.difference(ONCE, changed))
  end

  def test_the_overloads_of_a_method_keep_their_order
    first = "class ::Sheet\n  def cut: (::Integer) -> ::Sheet\n         | (::String) -> nil\nend\n"
    second = "class ::Sheet\n  def cut: (::String) -> nil\n         | (::Integer) -> ::Sheet\nend\n"
    assert_equal ["class ::Sheet"], Declared.difference(first, second).keys
  end

  def test_the_definitions_of_one_method_keep_their_order
    first = <<~RBS
      class ::Sheet
        def cut: (::Integer) -> ::Sheet
      end
      class ::Sheet
        def cut: (::String) -> nil | ...
        def label: () -> ::String
      end
    RBS
    second = <<~RBS
      class ::Sheet
        def label: () -> ::String
        def cut: (::String) -> nil | ...
      end
      class ::Sheet
        def cut: (::Integer) -> ::Sheet
      end
    RBS
    integer = "def cut: (::Integer) -> ::Sheet"
    string = "def cut: (::String) -> nil\n       | ..."
    label = "def label: () -> ::String"
    assert_equal({ "class ::Sheet" => { gone: [integer, string, label], added: [string, integer, label] } },
      Declared.difference(first, second))
  end

  def test_the_mixins_keep_their_order
    first = "class ::Sheet\n  include ::Folding\n  extend ::Cutting\n  include ::Stacking\nend\n"
    second = "class ::Sheet\n  include ::Stacking\n  extend ::Cutting\n  include ::Folding\nend\n"
    assert_equal ["class ::Sheet"], Declared.difference(first, second).keys
    assert_empty Declared.difference(first, "class ::Sheet\n  include ::Folding\n  extend ::Cutting\nend\nclass ::Sheet\n  include ::Stacking\nend\n")
  end

  def test_a_bare_private_counts_for_the_members_after_it
    bare = "class ::Sheet\n  def label: () -> ::String\n  private\n  def crease: () -> ::Crease\n  attr_reader size: ::Integer\n  public\n  def fold: () -> void\nend\n"
    said = "class ::Sheet\n  private attr_reader size: ::Integer\n  def fold: () -> void\n  private def crease: () -> ::Crease\n  def label: () -> ::String\nend\n"
    assert_empty Declared.difference(bare, said)
    refute_empty Declared.difference(bare, bare.sub("  private\n", ""))
  end

  def test_a_declaration_inside_another_has_its_whole_name
    inside = "module ::Paper\n  class Sheet\n    def label: () -> ::String\n  end\n  SIZES: ::Array[::Integer]\nend\n"
    outside = "module ::Paper\nend\nclass ::Paper::Sheet\n  def label: () -> ::String\nend\n::Paper::SIZES: ::Array[::Integer]\n"
    assert_equal ["class ::Paper::Sheet", "constant ::Paper::SIZES", "module ::Paper"], Declared.in(inside).keys
    assert_equal Declared.in(outside).keys, Declared.in(inside).keys
  end

  def test_a_class_and_a_module_of_one_name_are_two_entries
    assert_equal({ "class ::Sheet" => { gone: ["class ::Sheet"], added: [] }, "module ::Sheet" => { gone: [], added: ["module ::Sheet"] } },
      Declared.difference("class ::Sheet\nend\n", "module ::Sheet\nend\n"))
  end

  def test_type_parameters_and_self_types_are_lines_of_the_head
    assert_equal({ "class ::Stack" => ["[T] < ::Paper"], "module ::Folding" => [": ::Paper"] },
      Declared.in("class ::Stack[T] < ::Paper\nend\nmodule ::Folding : ::Paper\nend\n"))
  end

  # Cutting a class at any points and dealing its members in any order
  # declares the same, as long as each method has one definition.
  def test_any_cut_and_any_order_of_single_definitions_declare_the_same
    names = %w[crease cut fold label stack top unfold]
    Hegel.test(test_cases: 100, database: nil) do |tc|
      chosen = names.first(tc.draw(integers(min_value: 1, max_value: names.size)))
      members = chosen.flat_map { ["  def #{_1}: () -> ::String\n", "  def self.#{_1}: (::Integer) -> void\n"] }
      whole = "class ::Sheet\n#{members.join}end\n"
      dealt = tc.draw(permutations(members))
      cuts = dealt.slice_when { tc.draw(booleans) }
      opened = cuts.map { "class ::Sheet\n#{_1.join}end\n" }.join
      assert_empty Declared.difference(whole, opened)
      dropped = cuts.to_a.flatten.drop(1)
      refute_empty Declared.difference(whole, "class ::Sheet\n#{dropped.join}end\n")
    end
  end
end
