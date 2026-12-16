# frozen_string_literal: true

# What the partial renders contract does on a made-up run: it writes no
# signature, it names what the gem reads through, and it stops the run
# when the conformance saw another answer.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "partial_renders"

class PartialRendersTest < Minitest::Test
  include Contracts::ContractCase

  BEFORE = "class ::Parcel\nend\n"
  SOURCES = { "lib/action_view/renderer/partial_renderer.rb" => { gem: "actionview-0.0.0", sha256: "f" * 64 } }.freeze
  SEEN = Contracts::PartialRenders::SEEN.transform_keys(&:to_sym)

  def test_it_renders_through_action_views_render_and_writes_no_signature
    text, = written("partial_renders", text: BEFORE, sources: SOURCES, seen: SEEN)
    assert_equal BEFORE, text
    simple, buffered = Contracts::PartialRenders.renders
    assert_equal Contracts::PartialRenders::BY, simple.fetch(:by)
    assert_equal [*simple.fetch(:by), Contracts::PartialRenders::BUFFER], buffered.fetch(:by)
    refute_equal simple.fetch(:bodies), buffered.fetch(:bodies)
  end

  # The gem gates the partials a render gives on this method.
  def test_it_renders_through_the_method_the_gem_names
    require_relative "../../../../../lib/sigfactory/templates"
    assert_equal Sigfactory::Templates::RENDER, Contracts::PartialRenders.renders.first[:method]
  end

  def test_another_answer_of_the_gems_stops_the_run
    seen = { **SEEN, controller: SEEN[:controller].merge("collection" => false) }
    assert_raises(RuntimeError) { written("partial_renders", text: BEFORE, sources: SOURCES, seen:) }
  end

  def test_a_view_without_the_controller_variables_stops_the_run
    assert_raises(RuntimeError) { written("partial_renders", text: BEFORE, sources: SOURCES, seen: { **SEEN, assigned: false }) }
  end
end
