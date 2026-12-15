# frozen_string_literal: true

# Holds the certificate of the flow contract to what it is for: Lean
# accepts the finders and fixture accessors the contract writes, and
# refuses a finder of another class, a nil where find_by! raises, a typed
# column left out or one too many, and an accessor arm that changed, also
# for a model and a fixture set wider than one theorem of the elaborator
# holds. Each case runs `certify` and Lean on a made-up output folder, so
# it needs `lean` and no application.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "flow"

class FlowCertificateTest < Minitest::Test
  include Contracts::ContractCase

  def model(columns) = { owner: "Parcel", columns: columns.map { { name: _1, type: "::String?" } } }

  def accessor(labels)
    label = "(#{labels.map { ":#{_1}" }.join(' | ')} | ::String)"
    "  def parcels: (#{label}) -> ::Parcel\n    | () -> ::Array[::Parcel]\n    | (#{label}, #{label}, *#{label}) -> ::Array[::Parcel]\n"
  end

  def signatures(columns, labels = %w[small])
    <<~RBS
      class ::Parcel
      #{Contracts::Flow.finders(model(columns), true)}end
      interface ::Parcel::_Rows
      #{Contracts::Flow.finders(model(columns), false)}end
      class ::ActiveSupport::TestCase
      #{accessor(labels)}end
    RBS
  end

  def certify(columns, text, labels: %w[small], rows: true)
    certified("flow", signatures: text, report: {
      finders: [{ owner: "Parcel", keys: columns, rows: }],
      fixtures: { parcels: { labels:, owner: "Parcel" } }
    })
  end

  def test_the_written_finders_and_accessors_are_accepted
    assert_equal [true, ""], certify(%w[id label], signatures(%w[id label]))
  end

  def test_a_changed_finder_is_refused
    text = signatures(%w[id label])
    ["(id: ::String?) -> ::Parcel?", "(id: ::String?) -> ::Parcel\n"].zip(["(id: ::String?) -> ::Stamp?", "(id: ::String?) -> ::Parcel?\n"]).each do |written, changed|
      changed_text = text.sub(written, changed)
      refute_equal text, changed_text, written
      refute certify(%w[id label], changed_text).first, changed
    end
  end

  def test_a_column_too_many_or_too_few_is_refused
    refute certify(%w[id], signatures(%w[id label])).first
    refute certify(%w[id label], signatures(%w[id])).first
  end

  def test_the_finders_of_rows_are_checked_only_where_the_report_says
    text = signatures(%w[id]).sub(/interface ::Parcel::_Rows\n.*?end\n/m, "")
    assert_equal [true, ""], certify(%w[id], text, rows: false)
    refute certify(%w[id], text).first
  end

  def test_a_changed_accessor_is_refused
    text = signatures(%w[id], %w[small large])
    ["-> ::Array[::Parcel]\n    | (", " | ::String)"].zip(["-> ::Parcel\n    | (", ")"]).each do |written, changed|
      changed_text = text.sub(written, changed)
      refute_equal text, changed_text, written
      refute certify(%w[id], changed_text, labels: %w[small large]).first, changed
    end
    refute certify(%w[id], text, labels: %w[small]).first
  end

  def test_a_wide_model_and_a_long_fixture_set_are_decided
    columns = (1..MANY).map { "column_#{_1}" }
    labels = (1..MANY).map { "label_#{_1}" }
    assert_equal [true, ""], certify(columns, signatures(columns, labels), labels:)
    refute certify(columns, signatures(columns.drop(1), labels), labels:).first
  end
end
