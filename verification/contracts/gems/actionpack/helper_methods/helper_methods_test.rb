# frozen_string_literal: true

# What the helper methods contract does on a made-up run: it writes no
# signature, and it stops the run when the conformance saw another
# answer.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "helper_methods"

class HelperMethodsTest < Minitest::Test
  include Contracts::ContractCase

  BEFORE = "class ::ParcelsController\nend\n"
  SOURCES = { "lib/abstract_controller/helpers.rb" => { gem: "actionpack-0.0.0", sha256: "f" * 64 } }.freeze
  SEEN = Contracts::HelperMethods::SEEN.transform_keys(&:to_sym)

  def test_it_forwards_helper_method_and_writes_no_signature
    text, = written("helper_methods", text: BEFORE, sources: SOURCES, seen: SEEN)
    assert_equal BEFORE, text
    assert_equal [{ method: "AbstractController::Helpers::ClassMethods#helper_method", by: Contracts::HelperMethods::BY }], Contracts::HelperMethods.forwards
  end

  def test_another_answer_of_the_gems_stops_the_run
    seen = { same: SEEN[:same].merge("a block" => false) }
    assert_raises(RuntimeError) { written("helper_methods", text: BEFORE, sources: SOURCES, seen:) }
  end
end
