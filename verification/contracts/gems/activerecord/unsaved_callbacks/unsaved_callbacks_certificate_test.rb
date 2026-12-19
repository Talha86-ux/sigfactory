# frozen_string_literal: true

# Lean holds the chains the conformance saw run before the write against
# its model of a save. Each change below adds or takes one away, and
# Lean refuses it.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "unsaved_callbacks"

class UnsavedCallbacksCertificateTest < Minitest::Test
  include Contracts::ContractCase

  SEEN = [%w[create around], %w[create before], %w[initialize after], %w[save around], %w[save before],
    %w[update around], %w[update before], %w[validate before], %w[validation after], %w[validation before]].freeze

  def certify(chains: SEEN)
    certified("unsaved_callbacks", report: { "observations" => { "chains" => chains } }, signatures: "")
  end

  def test_lean_holds_the_chains_and_each_change_is_refused
    assert_certificate(
      "an after save callback before the write" => { chains: SEEN + [%w[save after]] },
      "a chain the model does not hold" => { chains: SEEN + [%w[commit after]] },
      "no before update callback" => { chains: SEEN - [%w[update before]] },
      "no initialize callback" => { chains: SEEN - [%w[initialize after]] }
    ) { |**changed| certify(**changed) }
  end
end
