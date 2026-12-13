# frozen_string_literal: true

require "minitest/autorun"
require_relative "portable_typed_ids"

class PortableTypedIdsTest < Minitest::Test
  def files
    {
      "app/models/shelf.rb" => "class Shelf < ApplicationRecord; Id = Class.new(TypedId); attribute :id, Id.type; has_many :parcels, extend: ParcelListing; end",
      "app/models/parcel.rb" => "class Parcel < ApplicationRecord; Id = Class.new(TypedId); attribute :id, Id.type; attribute :shelf_id, Shelf::Id.type; end"
    }
  end

  def models
    [
      { owner: "Shelf", stem: "shelf", table: "shelves", path: "app/models/shelf.rb", columns: [{ name: "id", kind: :bigint }] },
      { owner: "Parcel", stem: "parcel", table: "parcels", path: "app/models/parcel.rb",
        columns: [{ name: "id", kind: :bigint }, { name: "shelf_id", kind: :integer }] }
    ]
  end

  def test_distinguishes_own_identifiers_and_foreign_keys
    bindings = PortableTypedIds.bindings(files, models)
    assert_equal [["Shelf", "id", "Shelf::Id"], ["Parcel", "id", "Parcel::Id"], ["Parcel", "shelf_id", "Shelf::Id"]],
      bindings.map { _1.values_at(:owner, :field, :nominal) }
    assert_equal "::Shelf::Id?", bindings.last.fetch(:read)
    readers = PortableTypedIds.collection_readers(files, models, bindings)
    assert_equal [["parcel_ids", "::Array[::Parcel::Id?]"]], readers.map { _1.values_at(:method, :type) }
  end

  def test_does_not_claim_a_mixed_cast_or_custom_foreign_key
    source = files
    parcel = source.fetch("app/models/parcel.rb")
    source["app/models/parcel.rb"] = parcel.sub("attribute :shelf_id, Shelf::Id.type;",
      "attribute :shelf_id, Shelf::Id.type; attribute :shelf_id, :integer;")
    bindings = PortableTypedIds.bindings(source, models)
    assert_equal %w[id id], bindings.map { _1.fetch(:field) }
    source["app/models/shelf.rb"] = source.fetch("app/models/shelf.rb").sub("extend: ParcelListing", "foreign_key: :other_id")
    assert_empty PortableTypedIds.collection_readers(source, models, bindings)
  end
end
