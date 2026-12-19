# frozen_string_literal: true

# What the controller renders contract does on a made-up run: it leaves
# the signatures as they are, since the gem declares the types itself;
# the checker holds the uses its examples name; and it stops when no
# conformance ran or the conformance saw another answer.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "controller_renders"
# The probe measures the uses with the checker of the pipeline.
require_relative "../../../../pipeline/chain"
# The gate the booted app answers lists the keys of the first overload.
require_relative "../../../../../lib/sigfactory/reflect"

class ControllerRendersTest < Minitest::Test
  include Contracts::ContractCase

  BEFORE = "class ::ParcelsController\nend\n"
  # Made-up evidence, for a run with no lock and no archives.
  SOURCES = { "lib/abstract_controller/rendering.rb" => { gem: "actionpack-0.0.0", sha256: "f" * 64 } }.freeze
  SEEN = Contracts::ControllerRenders::SEEN.transform_keys(&:to_sym)

  def test_the_signatures_stay
    text, = written("controller_renders", text: BEFORE, sources: SOURCES, seen: SEEN)
    assert_equal BEFORE, text
  end

  def test_the_checker_holds_the_uses_of_the_examples
    text, report = written("controller_renders", text: BEFORE, sources: SOURCES, seen: SEEN)
    assert_equal 2, Contracts::ControllerRenders.probe(text, report.merge(written: true))
  end

  # Reflect's gate asks whether a renderer holds a key of the first
  # overload, so it must name exactly those keys.
  def test_the_gate_names_the_keys_of_the_first_overload
    keys = Contracts::ControllerRenders::OPTIONS.scan(/\?(\w+):/).flatten
    assert_equal keys.sort, Sigfactory::Reflect::RENDER_KEYS.sort
  end

  def test_no_conformance_leaves_the_signatures_as_they_are
    assert_equal [BEFORE, { unresolved: "no conformance ran" }], written("controller_renders", text: BEFORE)
  end

  def test_a_redirect_that_gives_another_value_stops_the_run
    seen = SEEN.merge(plain: ["Array", true])
    assert_raises(RuntimeError) { written("controller_renders", text: BEFORE, sources: SOURCES, seen:) }
  end
end
