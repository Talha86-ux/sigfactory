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


  # A concern that as many models as MANY include, half of them through a
  # parent, with a shared reader whose type text is long.
  HOSTS = (1..MANY).map { "Crate#{_1}" }.freeze

  def wide(shared: LONG_TYPE, last: LONG_TYPE)
    direct = HOSTS.first(MANY / 2)
    inherited = HOSTS.drop(MANY / 2).to_h { [_1, direct.first] }
    types = direct.to_h { [_1, LONG_TYPE] }.merge(direct.first => last)
    row = { name: "Stamped", reader: "id", direct:, inherited:, inherited_queries: inherited, model_types: types }
    accepted(signatures: "interface ::Stamped::_Record\n  def id: () -> #{shared}\nend\n", row:)
  end

  def test_a_concern_of_many_hosts_is_accepted
    assert_equal [true, ""], wide
  end

  def test_a_shared_reader_narrowed_among_many_hosts_is_refused
    refute wide(last: "::Integer?").first
  end
end
