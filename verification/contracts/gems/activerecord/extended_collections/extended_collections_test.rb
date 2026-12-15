# frozen_string_literal: true

# What the contract writes for a made-up collection that a module
# extends: the collection's interface again from the target's rows, and a
# query and a where-chain interface whose steps keep the module. For a
# block it puts the module on the block's line for the checker. The
# certificate holds where, where.not, and the other steps to the extended
# relation, and fails on a step that lost it.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "extended_collections"

class ExtendedCollectionsTest < Minitest::Test
  include Contracts::ContractCase

  ROWS = <<~RBS
    interface ::Parcel::_Rows
      def where: (::Hash[untyped, untyped]) -> ::Parcel::_Query
               | () -> ::Parcel::_WhereChain
               | (::String, *untyped) -> ::Parcel::_Query
               | (*untyped) -> ::Parcel::_Query
      def order: (*untyped) -> ::Parcel::_Query
      def create!: () -> ::Parcel
      def pluck: (:id) -> ::Array[::Integer]
    end
    interface ::Parcel::_Query
      def where: (::Hash[untyped, untyped]) -> ::Parcel::_Query
               | () -> ::Parcel::_WhereChain
               | (::String, *untyped) -> ::Parcel::_Query
               | (*untyped) -> ::Parcel::_Query
      def order: (*untyped) -> ::Parcel::_Query
      def limit: (::Integer) -> ::Parcel::_Query
      def includes: (*untyped) -> ::Parcel::_Query
      def select: (*untyped) -> ::Parcel::_Query
      def count: () -> ::Integer
    end
    interface ::Parcel::_WhereChain
      def not: (::Hash[untyped, untyped]) -> ::Parcel::_Query
             | (::String, *untyped) -> ::Parcel::_Query
    end
  RBS
  INITIAL = "interface ::Crate::_Parcels\n  include ::Parcel::_Rows\nend\n"
  FILES = { "app/models/crate.rb" => "class Crate < ApplicationRecord\n  has_many :parcels do\n    def heading = 1\n  end\nend\n" }.freeze

  def row(block: false)
    mod = block ? "Crate::ParcelsAssociationExtension" : "ParcelListing"
    { owner: "Crate", association: "parcels", module: mod, interface: "::Crate::_Parcels", target: "Parcel", line: 2,
      methods: [{ name: "heading", type: "::String" }], **(block ? { path: "app/models/crate.rb", block: true } : {}) }
  end

  def report(rows, collection: true)
    named, blocks = rows.partition { !_1[:block] }
    { contracts: { association_extensions: { written: true, named:, blocks: } },
      model_queries: { models: [{ name: "Parcel", collection:, fields: { "id" => "::Integer" } }] } }
  end

  def test_the_collection_and_its_relations_keep_the_module
    text, written = written("extended_collections", text: ROWS + INITIAL, report: report([row]), checked: FILES)
    assert_equal ROWS + <<~RBS, text
      interface ::Crate::_Parcels
        def where: (::Hash[untyped, untyped]) -> (::Crate::_ParcelsQuery & ::ParcelListing)
          | () -> ::Crate::_ParcelsWhereChain
          | (::String, *untyped) -> (::Crate::_ParcelsQuery & ::ParcelListing)
          | (*untyped) -> (::Crate::_ParcelsQuery & ::ParcelListing)
        def order: (*untyped) -> (::Crate::_ParcelsQuery & ::ParcelListing)
        def create!: () -> ::Parcel
        def pluck: (:id) -> ::Array[::Integer]
      end
      interface ::Crate::_ParcelsQuery
        def where: (::Hash[untyped, untyped]) -> (::Crate::_ParcelsQuery & ::ParcelListing)
          | () -> ::Crate::_ParcelsWhereChain
          | (::String, *untyped) -> (::Crate::_ParcelsQuery & ::ParcelListing)
          | (*untyped) -> (::Crate::_ParcelsQuery & ::ParcelListing)
        def order: (*untyped) -> (::Crate::_ParcelsQuery & ::ParcelListing)
        def limit: (::Integer) -> (::Crate::_ParcelsQuery & ::ParcelListing)
        def includes: (*untyped) -> (::Crate::_ParcelsQuery & ::ParcelListing)
        def select: (*untyped) -> (::Crate::_ParcelsQuery & ::ParcelListing)
        def count: () -> ::Integer
      end
      interface ::Crate::_ParcelsWhereChain
        def not: (::Hash[untyped, untyped]) -> (::Crate::_ParcelsQuery & ::ParcelListing)
          | (::String, *untyped) -> (::Crate::_ParcelsQuery & ::ParcelListing)
      end
    RBS
    assert_equal [true], written.fetch(:refined).map { _1[:refined] }
    assert_empty written.fetch(:annotations, [])
  end

  def test_a_block_gets_its_module_on_its_line
    _, written = written("extended_collections", text: ROWS + INITIAL, report: report([row(block: true)]), files: FILES, checked: FILES)
    assert_equal "  has_many :parcels do # @implements ::Crate::ParcelsAssociationExtension\n",
      Contracts.annotated(FILES, written.fetch(:annotations)).fetch("app/models/crate.rb").lines[1]
  end

  def test_a_target_without_a_collection_is_left_as_it_is
    text, written = written("extended_collections", text: ROWS + INITIAL, report: report([row], collection: false), checked: FILES)
    assert_equal [ROWS + INITIAL, []], [text, written.fetch(:refined)]
    text, = written("extended_collections", text: ROWS + INITIAL, report: {}, checked: FILES)
    assert_equal ROWS + INITIAL, text
  end

  def certify(text)
    refined = [row.merge(refined: true)]
    certified("extended_collections", report: { refined: }, signatures: text)
  end

  def test_the_negated_table_keeps_its_argument_and_the_extension
    rows = ROWS.sub(/(def not:.*\n.*\n)/) { "#{$1}         | ({ shelves: ::Shelf::query_attributes }) -> ::Parcel::_Query\n" }
    text, = written("extended_collections", text: rows + INITIAL, report: report([row]), checked: FILES)
    assert_equal [true, ""], certify(text)
    shape = "({ shelves: ::Shelf::query_attributes }) -> (::Crate::_ParcelsQuery & ::ParcelListing)"
    assert_includes text, shape
    refute certify(text.sub(shape, shape.sub("shelves:", "items:"))).first
    refute certify(text.sub(shape, shape.sub(/ -> .*/, " -> ::Parcel::_Query"))).first
  end

  def test_the_certificate_holds_each_step_to_the_extended_relation
    text, = written("extended_collections", text: ROWS + INITIAL, report: report([row]), checked: FILES)
    ok, printed = certify(text)
    assert ok, printed
    lost = text.sub("def limit: (::Integer) -> (::Crate::_ParcelsQuery & ::ParcelListing)", "def limit: (::Integer) -> ::Parcel::_Query")
    refute_equal text, lost
    refute certify(lost).first
  end

  def test_the_certificate_holds_a_blocks_sum_to_the_targets_query
    block = row(block: true).merge(methods: [{ name: "paid_total", type: "(::Money | 0)", column: "total", field: "status", value: "paid" }])
    sums = "  def sum: (:total | :weight) -> (::Money | 0)\n       | (:count) -> ::Integer\n"
    text, written = written("extended_collections", text: ROWS.sub("  def count: () -> ::Integer\n", sums) + INITIAL,
      report: report([block]), files: FILES, checked: FILES)
    ok, printed = certified("extended_collections", report: { refined: written.fetch(:refined) }, signatures: text)
    assert ok, printed
    integer = text.sub("(:total | :weight) -> (::Money | 0)", "(:total | :weight) -> ::Integer")
    refute certified("extended_collections", report: { refined: written.fetch(:refined) }, signatures: integer).first
  end

  def test_the_certificate_takes_many_collections
    rows = (1..MANY).map { |n| row.merge(owner: "Crate#{n}", interface: "::Crate#{n}::_Parcels") }
    text = ROWS + rows.map { "interface #{_1[:interface]}\n  include ::Parcel::_Rows\nend\n" }.join
    text, written = written("extended_collections", text:, report: report(rows), checked: FILES)
    assert_equal MANY, written.fetch(:refined).size
    ok, printed = certified("extended_collections", report: { refined: written.fetch(:refined) }, signatures: text)
    assert ok, printed
  end
end
