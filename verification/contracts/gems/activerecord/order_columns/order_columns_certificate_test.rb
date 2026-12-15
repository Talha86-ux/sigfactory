# frozen_string_literal: true

# Holds the certificate of the order contract to what it is for: Lean
# accepts the order and last overloads the contract writes, and refuses
# a column left out of one form, a column too many, a changed result,
# and a last that gives another class, also for a model wider than one
# theorem holds. Each case runs `certify` and Lean on a made-up output
# folder, so it needs `lean` and no application.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "order_columns"

class OrderColumnsCertificateTest < Minitest::Test
  include Contracts::ContractCase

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

  def test_the_written_overloads_are_accepted
    assert_equal [true, ""], certify(%w[id label], signatures(%w[id label]))
  end

  def test_a_changed_form_is_refused
    text = signatures(%w[id label])
    [[%( | "label desc"), ""], ["?label: (:asc | :desc)", "?label: :asc"], [", ?label: (:asc | :desc)", ""],
      [") -> ::Parcel::_Query\n           | ({", ") -> ::Parcel\n           | ({"]].each do |written, changed|
      changed_text = text.gsub(written, changed)
      refute_equal text, changed_text, written
      refute certify(%w[id label], changed_text).first, changed
    end
  end

  def test_a_column_too_many_or_too_few_is_refused
    refute certify(%w[id], signatures(%w[id label])).first
    refute certify(%w[id label], signatures(%w[id])).first
  end

  def test_a_last_of_another_class_is_refused
    refute certify(%w[id], signatures(%w[id], last: LAST.sub("::Array[::Parcel]", "::Array[::Stamp]"))).first
  end

# Without the finders, the relation has the Symbol and hash forms alone,
# and the certificate holds it to those.
def test_the_premise_free_forms_alone_are_accepted_without_the_finders
  order = Contracts::OrderColumns.order_members(%w[id label], "::Parcel", raw: false)
  text = "interface ::Parcel::_Query\n#{order}end\n"
  report = { models: [{ name: "Parcel", order_columns: %w[id label], raw: false, class_order: false, class_last: false, collection: true }] }
  assert_equal [true, ""], certified("order_columns", report:, signatures: text)
  refute certified("order_columns", report:, signatures: signatures(%w[id label])).first
end

# A model with many columns: one theorem holds them all, and Lean
  # decides it in the kernel.
  def test_a_wide_model_is_accepted
    columns = (1..90).map { "field_#{_1}" }
    assert_equal [true, ""], certify(columns, signatures(columns))
  end


  # A last that the application writes with a long type is refused by
  # Lean, not by the text that holds it.
  def test_a_last_with_a_long_type_is_refused
    columns = (1..MANY).map { "field_#{_1}" }
    refute certify(columns, signatures(columns, last: LAST.sub("::Parcel?", "::Set[#{LONG_TYPE}]?"))).first
  end
end
