# frozen_string_literal: true

# Exercise schema and model migrations on the same caller code: verify that
# column removal, column type changes, null-constraint changes, and association
# changes report the exact broken caller lines and match Migration.lean.
require "minitest/autorun"
require_relative "migration_compatibility"

class MigrationCompatibilityTest < Minitest::Test
  OLD_MODELS = {
    "app/models/application_record.rb" => "class ApplicationRecord < ActiveRecord::Base\nend\n",
    "app/models/customer.rb" => "class Customer < ApplicationRecord\nend\n",
    "app/models/coupon.rb" => "class Coupon < ApplicationRecord\nend\n",
    "app/models/line_item.rb" => "class LineItem < ApplicationRecord\n  belongs_to :order\nend\n",
    "app/models/order.rb" => <<~RUBY
      class Order < ApplicationRecord
        belongs_to :customer
        belongs_to :coupon, optional: true
        has_many :line_items
      end
    RUBY
  }.freeze

  OLD_SCHEMA = <<~RUBY
    ActiveRecord::Schema[8.1].define(version: 1) do
      create_table "customers", force: :cascade do |t|
        t.string "name", null: false
      end

      create_table "coupons", force: :cascade do |t|
        t.string "code", null: false
      end

      create_table "orders", force: :cascade do |t|
        t.integer "customer_id", null: false
        t.integer "coupon_id"
        t.string "status", null: false
        t.text "note"
      end

      create_table "line_items", force: :cascade do |t|
        t.integer "order_id", null: false
        t.string "sku", null: false
      end
    end
  RUBY

  CALLERS = {
    "app/services/order_caller.rb" => <<~RUBY
      class OrderCaller
        def note_text(order) = order.note&.upcase
        def clear_note(order) = order.update!(note: nil)
        def set_note(order) = order.update!(note: "rush")
        def set_status(order) = order.update!(status: "paid")
        def coupon_code(order) = order.coupon&.code
        def item_count(order) = order.line_items.count
      end
    RUBY
  }.freeze

  CALLER_RBS = <<~RBS
    class ::OrderCaller
      def note_text: (::Order) -> ::String?
      def clear_note: (::Order) -> true?
      def set_note: (::Order) -> true?
      def set_status: (::Order) -> true?
      def coupon_code: (::Order) -> ::String?
      def item_count: (::Order) -> ::Integer
    end
  RBS

  def compare_with(new_models: OLD_MODELS, new_schema: OLD_SCHEMA, callers: CALLERS, caller_rbs: CALLER_RBS)
    MigrationCompatibility.compare(
      old_models: OLD_MODELS, old_schema: OLD_SCHEMA,
      new_models:, new_schema:, callers:, caller_rbs:
    )
  end

  def test_adding_a_column_is_compatible
    new_schema = OLD_SCHEMA.sub('t.text "note"', "t.text \"note\"\n    t.string \"reference\"")
    result = compare_with(new_schema:)
    assert_empty result[:old_errors]
    assert_empty result[:broken_calls]
    assert_equal [{ kind: :column_added, model: "Order", column: "reference" }], result[:changes]

    cert = MigrationCompatibility.certificate(result[:old_report], result[:new_report], [
      { op: { kind: :read_column, model: "Order", column: "note", expects_non_nil: false }, expected: nil },
      { op: { kind: :write_column, model: "Order", column: "note", value_type: :text, passes_nil: true }, expected: nil },
      { op: { kind: :read_association, model: "Order", association: "coupon", expected_kind: :belongs_to, expected_target: "Coupon" }, expected: nil }
    ])
    assert MigrationCompatibility.verify_certificate(cert)
  end

  def test_removing_a_column_breaks_reads_and_writes
    new_schema = OLD_SCHEMA.sub("    t.text \"note\"\n", "")
    result = compare_with(new_schema:)
    assert_empty result[:old_errors]
    assert_equal [{ kind: :column_removed, model: "Order", column: "note" }], result[:changes]
    assert_equal [
      [2, "Ruby::NoMethod"],
      [3, "Ruby::InsufficientKeywordArguments"],
      [3, "Ruby::UnexpectedKeywordArgument"],
      [4, "Ruby::InsufficientKeywordArguments"],
      [4, "Ruby::UnexpectedKeywordArgument"]
    ], result[:broken_calls].map { _1.values_at(:line, :id) }

    cert = MigrationCompatibility.certificate(result[:old_report], result[:new_report], [
      { op: { kind: :read_column, model: "Order", column: "note", expects_non_nil: false },
        expected: { kind: :column_removed, model: "Order", column: "note" } },
      { op: { kind: :write_column, model: "Order", column: "note", value_type: :text, passes_nil: false },
        expected: { kind: :column_removed, model: "Order", column: "note" } }
    ])
    assert MigrationCompatibility.verify_certificate(cert)
  end

  def test_tightening_null_constraint_breaks_only_nil_write
    new_schema = OLD_SCHEMA.sub('t.text "note"', 't.text "note", null: false')
    result = compare_with(new_schema:)
    assert_empty result[:old_errors]
    assert_equal [{ kind: :null_tightened, model: "Order", column: "note" }], result[:changes]
    assert_equal [[3, "Ruby::ArgumentTypeMismatch"]],
      result[:broken_calls].map { _1.values_at(:line, :id) }

    cert = MigrationCompatibility.certificate(result[:old_report], result[:new_report], [
      { op: { kind: :write_column, model: "Order", column: "note", value_type: :text, passes_nil: true },
        expected: { kind: :column_became_required, model: "Order", column: "note" } },
      { op: { kind: :write_column, model: "Order", column: "note", value_type: :text, passes_nil: false },
        expected: nil }
    ])
    assert MigrationCompatibility.verify_certificate(cert)
  end

  def test_relaxing_null_constraint_preserves_writes_and_flags_non_nil_read_in_lean
    new_schema = OLD_SCHEMA.sub('t.string "status", null: false', 't.string "status"')
    result = compare_with(new_schema:)
    assert_empty result[:old_errors]
    assert_empty result[:broken_calls]
    assert_equal [{ kind: :null_relaxed, model: "Order", column: "status" }], result[:changes]

    cert = MigrationCompatibility.certificate(result[:old_report], result[:new_report], [
      { op: { kind: :write_column, model: "Order", column: "status", value_type: :string, passes_nil: false },
        expected: nil },
      { op: { kind: :write_column, model: "Order", column: "status", value_type: :string, passes_nil: true },
        expected: nil },
      { op: { kind: :read_column, model: "Order", column: "status", expects_non_nil: true },
        expected: { kind: :column_became_nullable, model: "Order", column: "status" } }
    ])
    assert MigrationCompatibility.verify_certificate(cert)
  end

  def test_changing_column_type_breaks_reads_and_writes
    new_schema = OLD_SCHEMA.sub('t.text "note"', 't.integer "note"')
    result = compare_with(new_schema:)
    assert_empty result[:old_errors]
    assert_equal [{ kind: :column_type_changed, model: "Order", column: "note", from: :text, to: :integer }], result[:changes]
    assert_equal [[2, "Ruby::NoMethod"], [4, "Ruby::ArgumentTypeMismatch"]],
      result[:broken_calls].map { _1.values_at(:line, :id) }

    cert = MigrationCompatibility.certificate(result[:old_report], result[:new_report], [
      { op: { kind: :read_column, model: "Order", column: "note", expects_non_nil: false },
        expected: { kind: :column_type_changed, model: "Order", column: "note", from: :text, to: :integer } },
      { op: { kind: :write_column, model: "Order", column: "note", value_type: :text, passes_nil: false },
        expected: { kind: :column_type_changed, model: "Order", column: "note", from: :text, to: :integer } }
    ])
    assert MigrationCompatibility.verify_certificate(cert)
  end

  def test_removing_foreign_key_breaks_belongs_to_association
    new_schema = OLD_SCHEMA.sub("    t.integer \"coupon_id\"\n", "")
    result = compare_with(new_schema:)
    assert_empty result[:old_errors]
    assert_includes result[:changes], { kind: :column_removed, model: "Order", column: "coupon_id" }
    assert_includes result[:changes], { kind: :foreign_key_removed, model: "Order", association: "coupon", foreign_key: "coupon_id" }
    assert_equal [[6, "Ruby::NoMethod"]], result[:broken_calls].map { _1.values_at(:line, :id) }

    cert = MigrationCompatibility.certificate(result[:old_report], result[:new_report], [
      { op: { kind: :read_association, model: "Order", association: "coupon", expected_kind: :belongs_to, expected_target: "Coupon" },
        expected: { kind: :foreign_key_removed, model: "Order", association: "coupon", foreign_key: "coupon_id" } }
    ])
    assert MigrationCompatibility.verify_certificate(cert)
  end

  def test_changing_association_kind_and_target_break_callers
    new_models = OLD_MODELS.merge(
      "app/models/order.rb" => <<~RUBY
        class Order < ApplicationRecord
          belongs_to :customer
          belongs_to :coupon, optional: true, class_name: "Customer"
          has_one :line_items, class_name: "LineItem"
        end
      RUBY
    )
    result = compare_with(new_models:)
    assert_empty result[:old_errors]
    assert_includes result[:changes], { kind: :association_target_changed, model: "Order", association: "coupon", from: "Coupon", to: "Customer" }
    assert_includes result[:changes], { kind: :association_kind_changed, model: "Order", association: "line_items", from: :has_many, to: :has_one }
    assert_equal [[6, "Ruby::NoMethod"], [7, "Ruby::NoMethod"]],
      result[:broken_calls].map { _1.values_at(:line, :id) }

    cert = MigrationCompatibility.certificate(result[:old_report], result[:new_report], [
      { op: { kind: :read_association, model: "Order", association: "coupon", expected_kind: :belongs_to, expected_target: "Coupon" },
        expected: { kind: :association_target_changed, model: "Order", association: "coupon", from: "Coupon", to: "Customer" } },
      { op: { kind: :read_association, model: "Order", association: "line_items", expected_kind: :has_many, expected_target: "LineItem" },
        expected: { kind: :association_kind_changed, model: "Order", association: "line_items", from: :has_many, to: :has_one } }
    ])
    assert MigrationCompatibility.verify_certificate(cert)
  end

  def test_lean_rejects_false_compatibility_claim
    new_schema = OLD_SCHEMA.sub("    t.text \"note\"\n", "")
    result = compare_with(new_schema:)
    tampered = MigrationCompatibility.certificate(result[:old_report], result[:new_report], [
      { op: { kind: :read_column, model: "Order", column: "note", expects_non_nil: false }, expected: nil }
    ])
    assert_raises(RuntimeError) { MigrationCompatibility.verify_certificate(tampered) }
  end
end
