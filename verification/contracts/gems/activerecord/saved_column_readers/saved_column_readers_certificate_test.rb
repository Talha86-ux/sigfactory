# frozen_string_literal: true

# Holds the certificate of the saved column reader contract to what it is
# for: it accepts the columns the contract named, and refuses a column
# that may hold NULL, one that is not plain, one of a kind the
# conformance did not see, and a reader that the signatures write
# without its nil, also for a model of 60 columns. Each case runs
# `certify` and Lean on a made-up output folder, so it needs `lean` and
# no application.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "saved_column_readers"

class SavedColumnReadersCertificateTest < Minitest::Test
  include Contracts::ContractCase

  KINDS = %w[integer bigint string text boolean datetime].freeze

  def self.column(name, kind, required: true, plain: true) = { model: "Parcel", column: name, kind:, required:, plain: }
  def column(...) = self.class.column(...)

  def signatures(columns)
    readers = columns.map { "  def #{_1[:column]}: () -> #{Contracts::SavedColumnReaders::KINDS.fetch(_1[:kind].to_sym).first}\n" }
    "class ::Parcel\n#{readers.join}end\n"
  end

  def certify(columns, kinds: KINDS, text: signatures(columns)) =
    certified("saved_column_readers", report: { columns:, kinds: }, signatures: text)

  COLUMNS = [self.column("label", "string"), self.column("sealed", "boolean"), self.column("sent_at", "datetime"), self.column("weight", "integer")].freeze

  def test_the_named_columns_are_accepted_and_each_change_is_refused
    assert_certificate(
      "a column the rule does not hold for: one that may be nil" => { columns: COLUMNS + [column("note", "text", required: false)] },
      "a column the rule does not hold for: one that is not plain" => { columns: COLUMNS + [column("code", "string", plain: false)] },
      "a column the rule does not hold for: a kind it was not checked for" => { kinds: KINDS - ["boolean"] }
    ) { |columns: COLUMNS, kinds: KINDS| certify(columns, kinds:) }
  end

  def test_a_reader_written_without_its_nil_is_refused
    text = signatures(COLUMNS)
    changed = text.sub("def label: () -> ::String?", "def label: () -> ::String")
    refute_equal text, changed
    assert_raises(RuntimeError) { certify(COLUMNS, text: changed) }
  end

  # A model of 60 columns: one list in one theorem.
  def test_a_model_of_many_columns_is_accepted
    many = (1..60).map { column("column_#{_1}", KINDS[_1 % KINDS.size]) }
    assert_equal [true, ""], certify(many)
  end
end
