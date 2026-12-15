# frozen_string_literal: true

# What the contract puts on the sheets of made-up parcel models: each
# column gets `name?` and its four dirty predicates, while a predicate
# defined by the model itself or already declared by an earlier family
# (such as an enum) is left out. And how the certificate deals a model's
# names into theorems of a bounded size.

require "minitest/autorun"
require "hegel"
require_relative "../../../contract_case"
require_relative "column_predicates"
require_relative "../../../../queries/portable_model_sheet"

class ColumnPredicatesTest < Minitest::Test
  include Contracts::ContractCase
  include Hegel::Syntax::Methods

  def sheet(body, name: "Parcel", columns: nil)
    klass = PortableSchema.parse("class #{name} < ApplicationRecord\n#{body}\nend").first
    columns ||= [{ name: "label", type: "::String?", kind: :string }]
    model = { columns:, blocked: [], associations: [] }
    PortableModelSheet.new(name, model, klass).tap do |sheet|
      sheet.key("label", write: "::String?", where: "::String?", pluck: "::String?")
    end
  end

  def test_column_and_dirty_predicates_are_emitted_and_existing_ones_skipped
    parcel = sheet("def label? = true\ndef label_changed?(*) = false")
    parcel.member(:enums, "  def saved_change_to_label?: () -> bool\n", on: %i[model])
    text, report = written("column_predicates", models: [parcel], sources: {})
    assert_equal "", text
    members = parcel.members(:model)
    refute_includes members, "  def label?: () -> bool\n"
    refute_includes members, "  def label_changed?: (?from: untyped, ?to: untyped) -> bool\n"
    refute_includes members, "  def saved_change_to_label?: (?from: untyped, ?to: untyped) -> bool\n"
    assert_includes members, "  def label_previously_changed?: (?from: untyped, ?to: untyped) -> bool\n"
    assert_includes members, "  def will_save_change_to_label?: (?from: untyped, ?to: untyped) -> bool\n"
    assert report.fetch(:written)
    assert_equal [{ name: "Parcel", predicates: [], dirty: %w[label_previously_changed? will_save_change_to_label?] }],
      report.fetch(:models)
  end

  def test_plain_column_gets_query_predicate_and_all_four_dirty_predicates
    parcel = sheet("")
    _, report = written("column_predicates", models: [parcel], sources: {})
    assert_equal [{ name: "Parcel", predicates: %w[label?],
      dirty: %w[label_changed? label_previously_changed? saved_change_to_label? will_save_change_to_label?] }],
      report.fetch(:models)
  end
  # Every name of a model lands in one theorem, on the side it came
  # from and in its order, and no theorem holds more than the bound.
  def test_the_slices_hold_every_name_once_within_the_bound
    Hegel.test(test_cases: 100, database: nil) do |tc|
      names = tc.draw(arrays(integers(min_value: 0, max_value: 400), max_size: 300, unique: true)).map { "n#{_1}?" }
      cut = tc.draw(integers(min_value: 0, max_value: names.size))
      predicates, dirty = names.first(cut), names.drop(cut)
      slices = Contracts::ColumnPredicates.slices(predicates, dirty)
      assert_equal predicates, slices.flat_map(&:first)
      assert_equal dirty, slices.flat_map(&:last)
      assert slices.all? { |pair| pair.sum(&:size).between?(1, Contracts::ColumnPredicates::SLICE) }
    end
  end
end
