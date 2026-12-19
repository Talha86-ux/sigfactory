# frozen_string_literal: true

require "test_helper"
require "hegel"
require "sigfactory/outline"
require "sigfactory/redefined"

# Redefined names the defs another definition of the same name on the same
# owner may replace. Ruby itself is the judge: a def it does not name must
# be the method a call reaches once the text is loaded.
class RedefinedTest < Minitest::Test
  include Hegel::Syntax::Methods

  PATH = "lib/box.rb"

  # Each form defines x and makes it return its own symbol, but for the
  # reader, which returns nil, and the def of another name.
  FORMS = [
    ->(i) { "def x = :d#{i}" },
    ->(i) { "define_method(:x) { :m#{i} }" },
    ->(i) { "send(:define_method, \"x\") { :s#{i} }" },
    ->(_) { "attr_reader :x" },
    ->(_) { "alias_method :x, :z" },
    ->(_) { "alias x z" },
    ->(_) { "def y = :y" }
  ].freeze

  def places(text) = Sigfactory::Redefined.places({ PATH => text })

  def test_a_def_left_unnamed_is_the_one_ruby_keeps
    Hegel.test(test_cases: 60, seed: 4) do |tc|
      picks = tc.draw(arrays(integers(min_value: 0, max_value: FORMS.size - 1), min_size: 1, max_size: 6))
      name = "RedefinedBox#{tc.draw(integers(min_value: 0, max_value: 1_000_000))}"
      lines = ["class #{name}", "  def z = :z"]
      picks.each { lines << "  #{FORMS.fetch(_1).call(lines.size + 1)}" }
      lines << "end"
      text = "#{lines.join("\n")}\n"
      Object.class_eval(text, PATH, 1)
      returned = Object.const_get(name).new.x if picks.any? { _1 != 6 }
      held = places(text)
      lines.each_with_index do |line, index|
        next unless line.start_with?("  def x")

        number = index + 1
        # A def kept with no reason must be the one a call reaches.
        assert_equal(returned == :"d#{number}", !held.key?([PATH, number]), text)
      end
    ensure
      Object.send(:remove_const, name) if name && Object.const_defined?(name, false)
    end
  end

  def test_the_side_and_the_owner_must_match
    text = <<~RUBY
      class Box
        def x = 1
        def self.y = 1
        class << self
          define_method(:x) { "s" }
        end
      end
      class Crate
        define_method(:y) { "c" }
      end
    RUBY
    assert_empty places(text)
  end

  def test_another_file_counts_whatever_the_order
    first = "class Box\n  def x = 1\nend\n"
    second = "class Box\n  attr_writer :x\n  attr_accessor :x\nend\n"
    found = Sigfactory::Redefined.places({ "a.rb" => first, "b.rb" => second })
    assert_equal({ ["a.rb", 2] => "attr_accessor at b.rb:3 may replace it" }, found)
  end

  def test_a_constant_receiver_and_a_class_eval_block_name_the_owner
    text = <<~RUBY
      module Shop
        class Box
          def x = 1
          def w = 1
        end
        Box.define_method(:x) { "o" }
        ::Shop::Box.class_eval do
          attr_reader :w
        end
      end
    RUBY
    assert_equal [["lib/box.rb", 3], ["lib/box.rb", 4]], places(text).keys.sort
  end

  def test_a_computed_name_or_a_later_body_replaces_any
    computed = "class Box\n  def x = 1\n  NAMES.each { define_method(_1) { 2 } }\nend\n"
    assert_equal ["define_method at lib/box.rb:3 may replace it"], places(computed).values
    sent = "class Box\n  def x = 1\n  send(name, :x)\nend\n"
    assert_equal ["send of a computed name at lib/box.rb:3 may replace it"], places(sent).values
    # A definer in a def runs when the def is called, after the class body.
    later = "class Box\n  def setup\n    self.class.send(:remove_method, :x)\n  end\n  def x = 1\nend\n"
    assert_equal [["lib/box.rb", 5]], places(later).keys
  end

  def test_a_frozen_literal_table_bounds_the_names
    text = <<~TEXT
      class Box
        OPS = [%i[plus + add], %i[minus -]].freeze
        OPS.each { |(name, op, other)| define_method(name) { op } }
        %w[open shut].each { |state| define_method("\#{state}?") { true } }
        def plus = 1
        def help = 1
        def open? = true
        def opened? = true
        def x = 1
      end
    TEXT
    found = places(text)
    assert_equal [["lib/box.rb", 5], ["lib/box.rb", 7]], found.keys.sort
  end

  def test_a_table_that_may_change_bounds_nothing
    thawed = "class Box\n  OPS = [:plus]\n  OPS.each { |name| define_method(name) { 1 } }\n  def help = 1\nend\n"
    assert_equal [["lib/box.rb", 4]], places(thawed).keys
    rewritten = "class Box\n  [:plus].each { |name| name = :help; define_method(name) { 1 } }\n  def help = 1\nend\n"
    assert_equal [["lib/box.rb", 3]], places(rewritten).keys
  end
end
