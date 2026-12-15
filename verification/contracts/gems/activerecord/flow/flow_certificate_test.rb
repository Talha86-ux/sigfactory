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

  # Each change of a written line names the line it takes away, so the
  # test fails when the line is no longer written.
  def changed(text, written, change)
    text.sub(written, change).tap { refute_equal text, _1, written }
  end

  def test_the_written_finders_and_accessors_are_accepted_and_each_change_is_refused
    text = signatures(%w[id label])
    assert_certificate(
      "a changed finder: a finder of another class" => { text: changed(text, "(id: ::String?) -> ::Parcel?", "(id: ::String?) -> ::Stamp?") },
      "a changed finder: a nil where find_by! raises" => { text: changed(text, "(id: ::String?) -> ::Parcel\n", "(id: ::String?) -> ::Parcel?\n") },
      "a column too many" => { columns: %w[id] },
      "a column too few" => { text: signatures(%w[id]) }
    ) { |columns: %w[id label], text: signatures(%w[id label])| certify(columns, text) }
  end

  def test_the_finders_of_rows_are_checked_only_where_the_report_says
    text = signatures(%w[id]).sub(/interface ::Parcel::_Rows\n.*?end\n/m, "")
    assert_certificate(
      "the finders of rows left out where the report says that it has rows" => { rows: true }
    ) { |rows: false| certify(%w[id], text, rows:) }
  end

  def test_the_written_accessor_is_accepted_and_each_change_is_refused
    text = signatures(%w[id], %w[small large])
    assert_certificate(
      "a changed accessor: one record where it gives many" => { text: changed(text, "-> ::Array[::Parcel]\n    | (", "-> ::Parcel\n    | (") },
      "a changed accessor: a label that is no String" => { text: changed(text, " | ::String)", ")") },
      "a changed accessor: a fixture set with a label less" => { labels: %w[small] }
    ) { |text: signatures(%w[id], %w[small large]), labels: %w[small large]| certify(%w[id], text, labels:) }
  end

  def test_a_wide_model_and_a_long_fixture_set_are_decided
    columns = (1..MANY).map { "column_#{_1}" }
    labels = (1..MANY).map { "label_#{_1}" }
    assert_certificate(
      "a column too few among many" => { text: signatures(columns.drop(1), labels) }
    ) { |text: signatures(columns, labels)| certify(columns, text, labels:) }
  end
end
