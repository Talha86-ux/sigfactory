# frozen_string_literal: true

# The pure parts of gamma_split.rb: the config it writes reads back as the
# sentences it withdrew, and the split of typed methods by hypothesis.
require "minitest/autorun"
require_relative "gamma_split"
require_relative "../../lib/sigfactory/outline"
require_relative "../../lib/sigfactory/plain"

class GammaSplitTest < Minitest::Test
  def test_every_shipped_hypothesis_reads_back_from_the_config
    sentences = GammaSplit.hypotheses
    refute_empty sentences
    text = GammaSplit.withdraw("Sigfactory.types_from_bodies = true", sentences)
    assert_equal sentences, Sigfactory::Plain.withdrawn(text).map(&:last)
    assert text.start_with?("Sigfactory.types_from_bodies = true\n"), "what the config said stays"
  end

  def test_a_sentence_with_quotes_and_interpolation_reads_back_as_written
    sentence = %(the app never calls "show" or writes \#{x} through a name built at run time)
    assert_equal [sentence], Sigfactory::Plain.withdrawn(GammaSplit.withdraw("", [sentence])).map(&:last)
  end

  def test_split_by_the_hypotheses_a_type_stands_on
    full = %w[A#a B#b C#c D#d]
    bare = %w[A#a]
    each = { "h1" => %w[A#a C#c D#d], "h2" => %w[A#a B#b D#d] }
    split = GammaSplit.split(full, bare, each)
    assert_equal [4, 1, 3], split.values_at("methods_typed", "unconditional", "conditional")
    gamma = split["methods"]["conditional"].to_h { [_1["method"], _1["gamma"]] }
    assert_equal({ "B#b" => ["h1"], "C#c" => ["h2"], "D#d" => [] }, gamma, "D#d stands on either one, so no single withdrawal takes it")
    assert_equal({ 0 => 1, 1 => 2 }, split["by_gamma_size"])
    assert_equal [{ "sentence" => "h1", "carried" => 1 }, { "sentence" => "h2", "carried" => 1 }], split["by_hypothesis"]
  end

  def test_a_type_that_stands_only_with_a_hypothesis_withdrawn_is_named
    split = GammaSplit.split(%w[A#a], %w[A#a B#b])
    assert_equal ["B#b"], split["typed_only_withdrawn"]
    refute split.key?("by_gamma_size"), "no per-hypothesis numbers without --each"
  end
end
