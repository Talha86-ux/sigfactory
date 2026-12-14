# frozen_string_literal: true

# Holds the certificate of the concern contract to what it is for: Lean
# accepts a shared reader that admits each host's own reader type, and
# the narrowed query of a subclass; it refuses a shared reader that the
# RBS alone narrows below a host's type, and a host whose reader type is
# taken out of the shared one. Each case runs `certify` and Lean on a
# made-up output folder, so it needs `lean` and no application.

require "minitest/autorun"
require_relative "../../../contract_case"

class ConcernsCertificateTest < Minitest::Test
  include Contracts::ContractCase

  SIGNATURES = <<~RBS
    interface ::Stamped::_Record
      def id: () -> (::Integer? | ::Keeper::Id?)
    end
  RBS

  ROW = { name: "Stamped", reader: "id", direct: %w[Crate Keeper], inherited: { "GiftCrate" => "Crate" },
    inherited_queries: { "GiftCrate" => "Crate" }, model_types: { "Crate" => "::Integer?", "Keeper" => "::Keeper::Id?" } }.freeze

  def accepted(signatures: SIGNATURES, row: ROW) = certified("concerns", report: { rows: [row] }, signatures:)

  def test_the_shared_reader_and_the_narrowed_query_are_accepted
    assert_equal [true, ""], accepted
  end

  def test_a_shared_reader_narrowed_in_the_rbs_alone_is_refused
    taken, printed = accepted(signatures: SIGNATURES.sub("(::Integer? | ::Keeper::Id?)", "::Integer?"))
    refute taken
    refute_empty printed
  end

  def test_a_host_type_left_out_of_the_shared_reader_is_refused
    refute accepted(row: ROW.merge(model_types: { "Crate" => "::Integer?", "Keeper" => "::String" })).first
  end
end
