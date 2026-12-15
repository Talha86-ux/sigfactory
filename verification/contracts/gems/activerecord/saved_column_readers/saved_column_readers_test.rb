# frozen_string_literal: true

# What the contract says on a made-up parcel model: the NOT NULL columns
# of the kinds its conformance saw give a value once saved; a column
# that may hold NULL, one the model normalizes, and one of another kind
# or another type are not named; and it says nothing when no conformance
# ran. It adds no signature in any case.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "saved_column_readers"

class SavedColumnReadersTest < Minitest::Test
  include Contracts::ContractCase

  TIME = "::Time | ::ActiveSupport::TimeWithZone"
  TEXT = "class ::Parcel\nend\n"

  MODELS = [{
    owner: "Parcel", table: "parcels", path: "app/models/parcel.rb",
    columns: [
      { name: "id", kind: :bigint, type: "::Integer?", required: true, normalization: nil },
      { name: "label", kind: :string, type: "::String?", required: true, normalization: nil },
      { name: "sealed", kind: :boolean, type: "bool?", required: true, normalization: nil },
      { name: "sent_at", kind: :datetime, codec: :datetime, type: "(#{TIME} | nil)", required: true, normalization: nil },
      # May hold NULL.
      { name: "note", kind: :text, type: "::String?", required: false, normalization: nil },
      # The model changes the value on the way.
      { name: "code", kind: :string, type: "::String?", required: true, normalization: "strip" },
      # A kind the contract does not speak of, and a reader of another type.
      { name: "price", kind: :decimal, type: "::BigDecimal?", required: true, normalization: nil },
      { name: "stamp_id", kind: :bigint, type: "::Stamp::Id?", required: true, normalization: nil }
    ]
  }, { owner: "Stamp", table: "stamps", path: "app/models/stamp.rb", columns: [{ name: "ink", kind: :string, type: "::String?", required: false, normalization: nil }] }].freeze

  ALL = %w[integer bigint string text boolean datetime].freeze

  def said(kinds: ALL, parts: [:datetime], models: MODELS)
    text, report = written("saved_column_readers", text: TEXT, report: { models: }, sources: {}, parts:, seen: { kinds: })
    assert_equal TEXT, text
    report
  end

  def row(reader, written, gives) = { owner: "::Parcel", reader:, written:, gives:, because: "parcels.#{reader} is NOT NULL" }

  def test_each_not_null_column_of_a_seen_kind_gives_a_value_once_saved
    report = said
    assert_equal [row("id", "::Integer?", "::Integer"), row("label", "::String?", "::String"), row("sealed", "bool?", "bool"),
                  row("sent_at", "#{TIME} | nil", TIME)], report.fetch(:saved)
    assert_equal %w[id label sealed sent_at], report.fetch(:columns).map { _1[:column] }
    assert report[:written]
  end

  def test_a_lock_whose_datetime_codec_reads_otherwise_keeps_the_other_kinds
    assert_equal %w[id label sealed], said(parts: []).fetch(:saved).map { _1[:reader] }
  end

  def test_a_kind_the_conformance_did_not_see_is_left_out
    assert_equal %w[id sent_at], said(kinds: %w[bigint datetime]).fetch(:saved).map { _1[:reader] }
  end

  def test_a_run_with_no_such_column_says_nothing
    assert_equal [TEXT, {}], written("saved_column_readers", text: TEXT, report: { models: MODELS.last(1) })
  end

  def test_no_conformance_leaves_every_reader_as_it_is
    assert_equal [TEXT, { unresolved: "no conformance ran" }], written("saved_column_readers", text: TEXT, report: { models: MODELS })
  end
end
