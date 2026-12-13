# frozen_string_literal: true

require "minitest/autorun"
require_relative "constructors"
require_relative "constructor_certificates"

class ConstructorTest < Minitest::Test
  def example(extra = "")
    <<~RUBY
      class Pair
        attr_reader :chosen
        def initialize(first, second)
          @other = first
          @chosen = second
        end
        #{extra}
      end
    RUBY
  end

  def scan(source)
    Constructors.scan("app/pair.rb" => source)
  end

  def test_assignment_uses_the_binding_even_when_the_names_differ
    entry = scan(example("def change_other = @other = 42"))[:candidates].fetch(0)
    assert_equal 1, entry[:slot]
    assert_equal %w[first second], entry[:positionals]
    assert_includes Constructors.signature(entry), "[A] (top, A) -> ::Pair[A]"
  end

  def test_rejects_unknown_value_or_later_change
    [
      "def reset = @chosen = 0", "def reset = @chosen ||= 0", "def reset = @chosen += 1",
      "def reset = (@chosen, @other = [1, 2])", "attr_writer :chosen",
      "def reset = instance_variable_set(:@chosen, 1)", "def chosen = 0",
      "def self.new(*) = allocate", "def reset = remove_instance_variable(:@chosen)"
    ].each do |extra|
      report = scan(example(extra))
      assert_empty report[:candidates], extra
      refute_empty report[:rejected], extra
    end
    assert_empty scan(example.sub("@chosen = second", "@chosen = second.to_s"))[:candidates]
    assert_empty scan(example.sub("@chosen = second", "@chosen = second if first"))[:candidates]
    assert_empty scan(example.sub("@chosen = second", "@chosen = first; @chosen = second"))[:candidates]
  end

  def test_reopening_and_nonliteral_default
    report = Constructors.scan("pair.rb" => example, "patch.rb" => "class Pair; def chosen = 0; end")
    assert_equal "reopened class", report[:rejected].first[:reason]
    assert_empty scan(example.sub("first, second", "first, second = default"))[:candidates]
  end

  def test_omission_is_distinct_from_explicit_nil
    source = example.sub("first, second", 'first, second = "ok", flag: false')
    entry = scan(source)[:candidates].fetch(0)
    signature = Constructors.signature(entry)
    assert_includes signature, "[A] (top, A, ?flag: top) -> ::Pair[A]"
    assert_includes signature, "(top, ?flag: top) -> ::Pair[::String]"
    klass = Module.new.module_eval("#{source}\nPair")
    assert_equal "ok", klass.new(0).chosen
    assert_nil klass.new(0, nil).chosen

    rows = JSON.parse(JSON.generate([entry]))
    assert_raises(RuntimeError) { ConstructorCertificates.render(rows, signature.sub("::String", "::Integer")) }
    assert_raises(RuntimeError) { ConstructorCertificates.render(rows, signature.sub("chosen: T", "chosen: ::String")) }
    swapped = signature.sub("(top, A,", "(A, top,")
    assert_raises(RuntimeError) { ConstructorCertificates.render(rows, swapped) }
  end

  def test_swapped_slots_in_both_declarations_reach_the_kernel
    entry = scan(example)[:candidates].fetch(0)
    swapped = Constructors.signature(entry).sub("(top, A)", "(A, top)").sub("(top, T)", "(T, top)")
    rows = JSON.parse(JSON.generate([entry]))
    assert_includes ConstructorCertificates.render(rows, swapped), "Preserves ⟨2, 1⟩ ⟨2, 0⟩"
  end
end
