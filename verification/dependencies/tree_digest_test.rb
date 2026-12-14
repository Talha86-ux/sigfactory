# frozen_string_literal: true

require "minitest/autorun"
require "hegel"
require_relative "method_digests"

class TreeDigestTest < Minitest::Test
  include Hegel::Syntax::Methods

  def digest(source) = MethodDigests.methods(source).first.digest

  def digest_at(source, filepath) = TreeDigest.of(Prism.parse(source, filepath:).value.statements.body.first, Encoding::UTF_8)

  # A new Prism that adds or changes a node type or a field shows here
  # first. The fix is a new form, not an edit of this one: the lock's
  # digests are in tree-1.
  def test_the_form_is_the_one_the_bundles_prism_would_write
    table = TreeDigest.form.fetch("nodes")
    fresh = TreeDigest.from_reflection.fetch("nodes")
    lacking = fresh.reject { table[_1] == _2 }.keys
    assert_empty lacking, "node types tree-1 does not know as this Prism reads them: #{lacking.join(', ')}"
    assert_empty table.keys - fresh.keys
  end

  # Tokens in the same order, programs that differ: a token digest gave
  # each pair one digest.
  def test_the_same_tokens_in_another_program_differ
    [["def f; return 1; end", "def f; return\n1; end"],
     ["def f\n  x = 1\n  -2\nend", "def f\n  x = 1 -2\nend"],
     ["def f\n  foo\n  [1]\nend", "def f\n  foo [1]\nend"]].each do |one, other|
      refute_equal digest(one), digest(other), "#{one.inspect} and #{other.inspect}"
    end
  end

  def test_layout_and_comments_do_not_count
    [["def f\n  a(1)\nend", "def f\n  # note\n  a(1) # x\nend"], ["def f\n  a\n  b\nend", "def f\n  a\n\n  b\nend"],
     ["def f\n  a(1,\n    2)\nend", "def f\n  a(1, 2)\nend"], ["def f\n  [1,\n   2,\n  ]\nend", "def f\n  [1, 2,]\nend"],
     ["def f\n  a; b\nend", "def f\n  a\n  b\nend"], ["def f\n  x = a\n    .b\nend", "def f\n  x = a.b\nend"],
     ["def f\n  foo( # c\n    1)\nend", "def f\n  foo(1)\nend"]].each do |one, other|
      assert_equal digest(one), digest(other), "#{one.inspect} and #{other.inspect}"
    end
  end

  def test_the_magic_comment_reaches_the_digest_through_the_string_flags
    body = "def f\n  \"a\"\nend\n"
    refute_equal digest(body), digest("# frozen_string_literal: true\n#{body}")
  end

  def test_the_source_encoding_counts
    body = "def f\n  \"a\"\nend\n"
    refute_equal digest(body), digest("# encoding: us-ascii\n#{body}")
  end

  # __LINE__ is a value the place carries: moving the def moves it.
  def test_a_def_that_holds_line_differs_when_it_moves
    body = "def f\n  __LINE__\nend\n"
    refute_equal digest(body), digest("\n#{body}")
    assert_equal digest("def g\n  1\nend\n"), digest("\ndef g\n  1\nend\n")
  end

  def test_the_path_of_file_does_not_count
    body = "def f\n  __FILE__\nend\n"
    assert_equal digest_at(body, "a/one.rb"), digest_at(body, "b/two.rb")
  end

  def test_floats_count_by_their_value
    assert_equal digest("def f = 0.1"), digest("def f = 0.10")
    refute_equal digest("def f = 0.1"), digest("def f = 0.2")
  end

  def test_syntax_the_form_does_not_know_gives_no_digest_with_the_reason
    form = TreeDigest.form
    TreeDigest.instance_variable_set(:@form, form.merge("nodes" => form.fetch("nodes").except("ReturnNode")))
    TreeDigest.instance_variable_set(:@fields, nil)
    method = MethodDigests.methods("def lost_return\n  return 1\nend\n").first
    assert_nil method.digest
    assert_equal "syntax the digest form does not know: ReturnNode", method.reason
  ensure
    TreeDigest.instance_variable_set(:@form, form)
    TreeDigest.instance_variable_set(:@fields, nil)
  end

  def test_indentation_and_comments_never_change_the_digest
    lines = ["def total(items, rate = 0.5)", "sum = items.sum { _1 * rate }", "return sum if sum > 10 # cap",
             "\"done: \#{sum}\"", "end"]
    plain = digest(lines.join("\n"))
    Hegel.test(test_cases: 50, database: nil) do |tc|
      noisy = lines.map do |line|
        note = tc.draw(sampled_from(["", "# why\n", "\n", "=begin\nold\n=end\n"]))
        "#{note}#{' ' * tc.draw(integers(min_value: 0, max_value: 6))}#{line}"
      end
      assert_equal plain, digest(noisy.join("\n"))
    end
  end
end
