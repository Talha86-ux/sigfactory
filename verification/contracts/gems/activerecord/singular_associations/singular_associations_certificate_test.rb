# frozen_string_literal: true

# Holds the certificate of the has_one contract to what it is for: it
# accepts a reader written as the target or nil, and refuses a reader
# that drops the nil or reads another model, also for a target with a
# long name. Each case runs `certify` and Lean on a made-up output
# folder, so it needs `lean` and no application.

require "minitest/autorun"
require_relative "../../../contract_case"

class SingularAssociationsCertificateTest < Minitest::Test
  include Contracts::ContractCase

  def certify(target, reader)
    certified("singular_associations", report: { rows: [{ owner: "Buyer", name: "latest", target: }] },
      signatures: "class ::Buyer\n  def latest: () -> #{reader}\nend\n")
  end

  def test_the_written_reader_is_accepted
    assert_equal [true, ""], certify("Order", "::Order?")
  end

  def test_a_reader_without_nil_or_of_another_model_is_refused
    assert_raises(RuntimeError) { certify("Order", "::Order") }
    assert_raises(RuntimeError) { certify("Order", "::Buyer?") }
  end

  # A target whose name passes 100 characters.
  def test_a_long_target_is_accepted
    long = "Order#{'Line' * 25}"
    assert_equal [true, ""], certify(long, "::#{long}?")
  end
end
