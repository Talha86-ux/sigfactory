# frozen_string_literal: true

# Only the gem writes the types. The pipeline checks the yield and the fields.
require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "store_fields"

class StoreFieldsTest < Minitest::Test
  include Contracts::ContractCase

  SHOP = "class ::Parcel\nend\n"
  SOURCES = { "lib/active_record/typed_store/dsl.rb" => { gem: "activerecord-typedstore-0.0.0", sha256: "0" * 64 } }.freeze
  SEEN = { model_self: true, builder: true, fields: %w[string boolean integer] }.freeze

  def test_the_evidence_adds_no_second_signature
    text, = written("store_fields", text: SHOP, sources: SOURCES, seen: SEEN)
    assert_equal SHOP, text
    assert_equal %w[typed_store string boolean integer], Contracts::StoreFields.gives.map { _1.fetch(:method).split("#").last }
  end

  def test_the_receiver_argument_and_fields_all_matter
    [{ model_self: false }, { builder: false }, { fields: %w[string boolean] }].each do |change|
      assert_raises(RuntimeError) { written("store_fields", text: SHOP, sources: SOURCES, seen: SEEN.merge(change)) }
    end
    assert_equal [SHOP, { unresolved: "no conformance ran" }], written("store_fields", text: SHOP)
  end
end
