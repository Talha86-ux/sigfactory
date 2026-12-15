# frozen_string_literal: true

# The superclass of each class as made-up signatures declare it, and
# whether a chain of them reaches a base.

require "minitest/autorun"
require "hegel"
require_relative "declared_superclasses"

class DeclaredSuperclassesTest < Minitest::Test
  include Hegel::Syntax::Methods

  def test_each_class_maps_to_the_superclass_it_names
    text = <<~RBS
      module ::Post
      end
      class ::Post::Office < ::Post::Building
        class Counter < ::Desk
        end
      end
      class ::Post::Office
      end
      class ::Desk
      end
      module ::Post
        class Van < Truck
        end
      end
    RBS
    assert_equal({ "Post::Office" => "Post::Building", "Post::Office::Counter" => "Desk", "Desk" => nil, "Post::Van" => "Truck" },
      DeclaredSuperclasses.of(text))
  end

  def test_a_later_declaration_with_no_superclass_keeps_the_one_named
    assert_equal({ "Desk" => "Table" }, DeclaredSuperclasses.of("class ::Desk\nend\nclass ::Desk < ::Table\nend\nclass ::Desk\nend\n"))
  end

  def test_a_chain_that_leaves_the_declared_classes_or_loops_reaches_no_base
    declared = { "Van" => "Truck", "Truck" => "Vehicle", "Loop" => "Round", "Round" => "Loop" }
    assert DeclaredSuperclasses.reaches?("Van", ["Vehicle"], declared)
    refute DeclaredSuperclasses.reaches?("Van", ["Engine"], declared)
    refute DeclaredSuperclasses.reaches?("Loop", ["Vehicle"], declared)
    refute DeclaredSuperclasses.reaches?("Vehicle", ["Vehicle"], declared)
  end

  # A chain of classes written in any order, each opened any number of
  # times, reaches the base exactly when no link of it is missing.
  def test_a_chain_reaches_the_base_when_every_link_is_declared
    Hegel.test(test_cases: 100, database: nil) do |tc|
      size = tc.draw(integers(min_value: 1, max_value: 6))
      chain = (0...size).map { "Link#{_1}" }
      links = chain.each_with_index.map { |name, index| [name, chain[index + 1] || "Base"] }
      missing = tc.draw(booleans) ? tc.draw(integers(min_value: 0, max_value: size - 1)) : nil
      written = links.each_with_index.reject { |_, index| index == missing }.map(&:first)
      blocks = written.flat_map { |name, parent| ["class ::#{name} < ::#{parent}\nend\n"] + ["class ::#{name}\nend\n"] * tc.draw(integers(min_value: 0, max_value: 2)) }
      declared = DeclaredSuperclasses.of(tc.draw(permutations(blocks)).join)
      assert_equal missing.nil?, DeclaredSuperclasses.reaches?("Link0", ["Base"], declared)
    end
  end
end
