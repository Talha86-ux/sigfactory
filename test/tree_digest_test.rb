# frozen_string_literal: true

require "test_helper"
require "sigfactory/bodies"

# The digest of a def: which two texts share one, and which do not.
class TreeDigestTest < Minitest::Test
  PINNED = "6e70871ec0d25d0b4f3bbe2e409b1c929506bc2cc92a808c269dab72b9dcfdd0"

  def digest(source) = Sigfactory::Bodies.of(source).first.digest

  def digest_at(source, filepath)
    Sigfactory::TreeDigest.of(Prism.parse(source, filepath:).value.statements.body.first, Encoding::UTF_8)
  end

  # Tokens in the same order, programs that differ: a digest of the tokens
  # gave each pair one digest.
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

  # A record of digests outlives the Prism that wrote it only while the
  # form stays as it is: the digest of one def is held here as a value.
  def test_the_form_gives_the_digest_it_gave_before
    assert_equal "tree-1", Sigfactory::TreeDigest.form_name
    assert_equal PINNED, digest("def total(items, rate = 0.5)\n  items.sum { _1 * rate }\nend\n")
  end

  def test_syntax_the_form_does_not_know_gives_no_digest_with_the_reason
    form = Sigfactory::TreeDigest.form
    Sigfactory::TreeDigest.instance_variable_set(:@form, form.merge("nodes" => form.fetch("nodes").except("ReturnNode")))
    Sigfactory::TreeDigest.instance_variable_set(:@fields, nil)
    method = Sigfactory::Bodies.of("def lost_return\n  return 1\nend\n").first
    assert_nil method.digest
    assert_equal "syntax the digest form does not know: ReturnNode", method.reason
  ensure
    Sigfactory::TreeDigest.instance_variable_set(:@form, form)
    Sigfactory::TreeDigest.instance_variable_set(:@fields, nil)
  end
end
