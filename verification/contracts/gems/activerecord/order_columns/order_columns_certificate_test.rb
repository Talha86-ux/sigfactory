# frozen_string_literal: true

# Holds the certificate of the order contract to what it is for: Lean
# accepts the order and last overloads the contract writes, and refuses
# a column left out of one form, a column too many, a changed result,
# and a last that gives another class, also for a model wider than one
# theorem holds. Each case runs `certify` and Lean on a made-up output
# folder, so it needs `lean` and no application.

require "minitest/autorun"
require "hegel"
require_relative "../../../contract_case"
require_relative "order_columns"

class OrderColumnsCertificateTest < Minitest::Test
  include Contracts::ContractCase
  include Hegel::Syntax::Methods

  LAST = "  def last: (?nil) -> ::Parcel?\n          | (::Integer) -> ::Array[::Parcel]\n"

  def signatures(columns, order: Contracts::OrderColumns.order_members(columns, "::Parcel"), last: LAST)
    <<~RBS
      class ::Parcel
      #{order.sub('def order', 'def self.order')}#{last.sub('def last', 'def self.last')}end
      interface ::Parcel::_Query
      #{order}#{last}end
    RBS
  end

  def certify(columns, text)
    certified("order_columns",
      report: { models: [{ name: "Parcel", order_columns: columns, raw: true, class_order: true, class_last: true, collection: false }] },
      signatures: text)
  end

  # Each change of a written form names the form it takes away, so the
  # test fails when the form is no longer written.
  def changed(text, written, change)
    text.gsub(written, change).tap { refute_equal text, _1, written }
  end

  def test_the_written_overloads_are_accepted_and_each_change_is_refused
    text = signatures(%w[id label])
    assert_certificate(
      "a changed form: the descending String left out" => { text: changed(text, %( | "label desc"), "") },
      "a changed form: a direction left out" => { text: changed(text, "?label: (:asc | :desc)", "?label: :asc") },
      "a changed form: a column left out of the hash" => { text: changed(text, ", ?label: (:asc | :desc)", "") },
      "a changed form: an order that gives a record" => { text: changed(text, ") -> ::Parcel::_Query\n           | ({", ") -> ::Parcel\n           | ({") },
      "a column too many" => { columns: %w[id] },
      "a column too few" => { text: signatures(%w[id]) },
      "a last of another class" => { columns: %w[id], text: signatures(%w[id], last: LAST.sub("::Array[::Parcel]", "::Array[::Stamp]")) }
    ) { |columns: %w[id label], text: signatures(%w[id label])| certify(columns, text) }
  end

  def test_the_written_keys_survive_the_round_trip_in_both_positions
    Hegel.test(test_cases: 40, seed: 12) do |tc|
      size = tc.draw(integers(min_value: 1, max_value: 12))
      columns = Array.new(size) { |i| "stamp_#{i}" }
      members = Contracts::Written.new(signatures(columns)).methods("Parcel", :order, kind: :singleton)
      decoded = Contracts::OrderColumns.send(:decode_order, members.first.overloads.map(&:method_type))
      assert_equal columns, decoded.fetch(:keys)
      assert_equal columns, decoded.fetch(:rest)
    end
  end

  def test_a_single_key_is_required_in_both_positions
    columns = %w[stamp_0]
    [true, false].each do |raw|
      order = Contracts::OrderColumns.order_members(columns, "::Parcel", raw:)
      text = signatures(columns, order:, last: raw ? LAST : "")
      report = { models: [{ name: "Parcel", order_columns: columns, raw:, class_order: true, class_last: raw, collection: false }] }
      assert_certificate(
        "the wrong key in both positions" => [changed(text, ":stamp_0", ":label")],
        "a different rest" => [changed(text, "*(:stamp_0)", "*(:label)")],
        "no rest" => [changed(text, ", *(:stamp_0)", "")]
      ) { |signature = text| certified("order_columns", report:, signatures: signature) }
    end
  end

  # Without the finders, the relation has the Symbol and hash forms alone,
  # and the certificate holds it to those.
  def test_the_premise_free_forms_alone_are_accepted_without_the_finders
    order = Contracts::OrderColumns.order_members(%w[id label], "::Parcel", raw: false)
    report = { models: [{ name: "Parcel", order_columns: %w[id label], raw: false, class_order: false, class_last: false, collection: true }] }
    assert_certificate(
      "the forms of the finders without the finders" => [signatures(%w[id label])]
    ) { |text = "interface ::Parcel::_Query\n#{order}end\n"| certified("order_columns", report:, signatures: text) }
  end

  # A model with many columns: one theorem holds them all, and Lean
  # decides it in the kernel.
  def test_a_wide_model_is_accepted
    columns = (1..90).map { "field_#{_1}" }
    assert_equal [true, ""], certify(columns, signatures(columns))
  end

  # A last that the application writes with a long type is refused by
  # Lean, not by the text that holds it. Lean decides the statement of
  # last in the kernel, and the kernel refuses the proof of the false
  # statement as an application type mismatch of decide over lastShape,
  # not with "is false".
  def test_a_last_with_a_long_type_is_refused
    columns = (1..MANY).map { "field_#{_1}" }
    assert_certificate(
      refused: /\(kernel\) application type mismatch.*decide\s+\(lastShape/m,
      "a last with a long type" => { last: LAST.sub("::Parcel?", "::Set[#{LONG_TYPE}]?") }
    ) { |last: LAST| certify(columns, signatures(columns, last:)) }
  end
end
