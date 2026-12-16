# frozen_string_literal: true

# The archive observation must distinguish reuse from sharing. The
# pipeline leaves the test signatures to the gem.
require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "any_instance"
require_relative "../../../../pipeline/chain"

class AnyInstanceContractTest < Minitest::Test
  include Contracts::ContractCase

  SOURCES = { "lib/mocha/class_methods.rb" => { gem: "mocha-0.0.0", sha256: "a" * 64 } }.freeze
  SEEN = { proxy: "Mocha::ClassMethods::AnyInstance", repeated: true, separate: true }.freeze

  def test_the_pipeline_only_checks_the_observation
    before = "class ::Parcel\nend\n"
    text, report = written("any_instance", text: before, sources: SOURCES, seen: SEEN)
    assert_equal before, text
    assert_equal 1, Contracts::AnyInstance.probe(text, report.merge(written: true))
  end

  def test_no_shared_or_replaced_proxy
    %i[repeated separate].each do |key|
      assert_raises(RuntimeError) { written("any_instance", text: "", sources: SOURCES, seen: SEEN.merge(key => false)) }
    end
  end
end
