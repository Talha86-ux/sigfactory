# frozen_string_literal: true

# What the stream partials contract does on a made-up run: it writes no
# signature, it names what the gem reads through, and it stops the run
# when the conformance saw another answer.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "stream_partials"

class StreamPartialsTest < Minitest::Test
  include Contracts::ContractCase

  BEFORE = "class ::Parcel\nend\n"
  SOURCES = { "app/models/turbo/streams/tag_builder.rb" => { gem: "turbo-rails-0.0.0", sha256: "f" * 64 } }.freeze
  SEEN = Contracts::StreamPartials::SEEN.transform_keys(&:to_sym)

  def test_it_renders_through_turbo_stream_and_writes_no_signature
    text, = written("stream_partials", text: BEFORE, sources: SOURCES, seen: SEEN)
    assert_equal BEFORE, text
    assert_equal [{ method: "Turbo::StreamsHelper#turbo_stream", by: Contracts::StreamPartials::BY, bodies: {} }], Contracts::StreamPartials.renders
  end

  # Reflect reads the partial of a call of these actions, so the two
  # lists are one.
  def test_the_actions_are_the_ones_reflect_reads
    require_relative "../../../../../lib/sigfactory/reflect"
    assert_equal Sigfactory::Reflect::STREAM_ACTIONS, Contracts::StreamPartials::ACTIONS
  end

  def test_another_answer_of_the_gems_stops_the_run
    seen = { same: SEEN[:same].merge("append" => false) }
    assert_raises(RuntimeError) { written("stream_partials", text: BEFORE, sources: SOURCES, seen:) }
  end
end
