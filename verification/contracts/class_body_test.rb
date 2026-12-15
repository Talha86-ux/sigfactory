# frozen_string_literal: true

# Holds the class body reader to what it reads: a class by its whole name
# in either nesting, its superclass, and a mixin said at the top of its
# body, its aliases, a constant it assigns, and a loop of class_eval; and
# to what it does not: a mixin in a method, a block, a condition, or a
# comment, a class of another name, and a file that does not parse.

require "minitest/autorun"
require_relative "class_body"

class ClassBodyTest < Minitest::Test
  SOURCE = <<~RUBY
    module Depot
      class Crate < ::Depot::Box
        include Depot::Sealing
        extend Depot::Labels
        prepend Depot::Stamping
      end

      module Racks
        class Shelf < Crate
        end
      end
    end

    class Depot::Pallet < Depot::Crate
    end
  RUBY

  def test_a_class_is_found_by_its_whole_name_in_either_nesting
    assert_equal "Depot::Box", Contracts::ClassBody.superclass(SOURCE, "Depot::Crate")
    assert_equal "Crate", Contracts::ClassBody.superclass(SOURCE, "Depot::Racks::Shelf")
    assert_equal "Depot::Crate", Contracts::ClassBody.superclass(SOURCE, "::Depot::Pallet")
    assert_nil Contracts::ClassBody.superclass(SOURCE, "Crate")
    assert_nil Contracts::ClassBody.superclass(SOURCE, "Depot::Racks")
    assert_nil Contracts::ClassBody.superclass("class Crate <", "Crate")
  end

  def test_a_mixin_said_at_the_top_of_the_body
    assert Contracts::ClassBody.says?(SOURCE, "Depot::Crate", :include, "Depot::Sealing")
    assert Contracts::ClassBody.says?(SOURCE, "Depot::Crate", :extend, "::Depot::Labels")
    assert Contracts::ClassBody.says?(SOURCE, "Depot::Crate", :prepend, "Depot::Stamping")
    refute Contracts::ClassBody.says?(SOURCE, "Depot::Crate", :extend, "Depot::Sealing")
    refute Contracts::ClassBody.says?(SOURCE, "Depot::Pallet", :include, "Depot::Sealing")
  end

  def test_a_mixin_anywhere_else_is_not_read
    [
      "class Crate\n  def self.seal\n    include Sealing\n  end\nend\n",
      "class Crate\n  included { include Sealing }\nend\n",
      "class Crate\n  include Sealing if defined?(Sealing)\nend\n",
      "class Crate\n  # include Sealing\nend\n",
      "class Crate\n  include Sealing, Labels\nend\n",
      "class Crate\n  self.include Sealing\nend\n"
    ].each { refute Contracts::ClassBody.says?(_1, "Crate", :include, "Sealing"), _1 }
  end

  def test_the_aliases_said_at_the_top_of_the_body_in_order
    source = "class Crate\n  alias :lid :cover\n  alias_method :top, :lid\n  def seal\n    alias_method :no, :seal\n  end\n  alias_method :to, from\nend\n"
    assert_equal [%w[lid cover], %w[top lid]], Contracts::ClassBody.aliases(source, "Crate")
    assert_equal [], Contracts::ClassBody.aliases(source, "Shelf")
  end

def test_a_constant_assigned_at_the_top_of_the_body
  source = "class Crate\n  SIDES = TOP + BOTTOM\n  KINDS = %i[box bin].freeze\n  included do\n    LIDS = 1\n  end\nend\n"
  assert_equal "TOP + BOTTOM", Contracts::ClassBody.constant(source, "Crate", "SIDES")
  assert_equal "%i[box bin]", Contracts::ClassBody.constant(source, "Crate", "KINDS")
  assert_nil Contracts::ClassBody.constant(source, "Crate", "LIDS")
  assert_nil Contracts::ClassBody.constant(source, "Shelf", "SIDES")
end

def test_the_methods_a_loop_of_class_eval_defines
  source = <<~TEXT
    class Crate
      SIDES.each do |side|
        class_eval <<~METHOD, __FILE__, __LINE__ + 1
          def \#{side}(...)
            lid.\#{side}(...)
          end
        METHOD
      end
      KINDS.each { |kind| class_eval "def \#{kind}; end" }
      LIDS.each do |lid|
        define_method(lid) { lid }
      end
      def seal
        SEALS.each { |seal| class_eval <<~METHOD }
          def \#{seal}; end
        METHOD
      end
    end
  TEXT
  assert_equal [["SIDES", ["def \#{side}(...)", "lid.\#{side}(...)", "end"]]], Contracts::ClassBody.evals(source, "Crate")
  assert_equal [], Contracts::ClassBody.evals(source, "Shelf")
end
end
