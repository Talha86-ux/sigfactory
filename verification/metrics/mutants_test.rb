# frozen_string_literal: true

# Hold each edit to one place in a shop. Running the real contract tests
# belongs to the measurement, so these tests need no application or Lean.
require "minitest/autorun"
require "hegel"
require_relative "mutants"

class MutantsTest < Minitest::Test
  include Hegel::Syntax::Methods

  def test_the_other_members_and_the_input_stay_the_same
    Hegel.test(test_cases: 40, database: nil) do |tc|
      type = tc.draw(sampled_from(["bool", "::String?", "::Array[::String]", "(::Symbol | nil)", '"red"']))
      before = "class ::Shop\n  def price: () -> ::Integer\nend\n"
      member = "  def label: () -> #{type}\n"
      tail = "  def total: () -> ::Integer\nend\n"
      prefix = "#{before}class ::Shop\n"
      original = prefix + member + tail
      Mutants::SIGNATURES.each do |mode|
        changed, = Mutants.signature(original, mode, before)
        refute_equal original, changed
        assert changed.start_with?(prefix)
        assert changed.end_with?(tail)
        assert_equal original, prefix + member + tail
        assert_equal mode == "method", !changed.include?("def label:")
      end
    end
  end

  def test_dropping_an_overloaded_method_leaves_no_overload
    text = "class ::Shop\n  def find: (::Integer) -> ::String\n          | (::String) -> ::String\nend\n"
    changed, = Mutants.signature(text, "method")
    assert_empty RBS::Parser.parse_signature(changed).last.first.members
  end

  def test_a_checker_and_its_theorem_change_separately
    check = "def accepts (b : Bool) : Bool :=\n  b"
    proof = "theorem keeps : accepts true = true := by\n  rfl"
    source = "#{check}\n\n#{proof}\n"
    edits = Mutants.lean(source)
    assert_equal "#{check}\n\n\n", edits.fetch("delete theorem keeps")
    assert_equal "def accepts (b : Bool) : Bool := true\n\n#{proof}\n", edits.fetch("accepts always true")
  end

  def test_syntax_is_independent_of_whether_the_proof_holds
    Dir.mktmpdir do |dir|
      File.write("#{dir}/wrong.lean", "theorem broken : False := by trivial\n")
      assert Mutants.parses?(dir, ["wrong.lean"])
      File.write("#{dir}/wrong.lean", "theorem broken : := by\n")
      refute Mutants.parses?(dir, ["wrong.lean"])
    end
  end
end
