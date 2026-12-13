# frozen_string_literal: true

require "minitest/autorun"
require_relative "portable_singular_associations"

class PortableSingularAssociationsTest < Minitest::Test
  def contract(source)
    PortableSingularAssociations.contract(PortableSchema.parse(source).first)
  end

  def test_recovers_an_ordered_target_from_literal_options
    row = contract('has_one :latest, -> { order(placed_at: :desc, id: :asc) }, class_name: "Order"')
    assert_equal({ class_name: "Order", order: { "placed_at" => "desc", "id" => "asc" } }, row)
    assert_equal({ class_name: nil, order: nil }, contract("has_one :order"))
  end

  def test_rejects_unresolved_targets_or_scopes
    assert_nil contract("has_one :latest, -> { order(placed_at: direction) }")
    assert_nil contract("has_one :latest, -> { order(sql) }")
    assert_nil contract("has_one :latest, class_name: klass")
    assert_nil contract('has_one :latest, class_name: "Order", foreign_key: :buyer_id')
  end
end
