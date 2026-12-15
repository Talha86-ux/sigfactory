# frozen_string_literal: true

# Keep grouped and unknown scopes out of a shared count declaration.
# Only the shape of a written signature is checked here. The conformance
# asks the adapter about real counts.

require "minitest/autorun"
require "hegel"
require_relative "../../../contract_case"
require_relative "../../../../application/portable"
require_relative "collection_counts"

class CollectionCountsTest < Minitest::Test
  include Contracts::ContractCase
  include Hegel::Syntax::Methods

  Count = Contracts::CollectionCounts
  EDGE = { type: "::Parcel::_Rows", target: "Parcel", kind: :has_many }.freeze
  BEFORE = "class ::Parcel\nend\ninterface ::Parcel::_Rows\n  def count: () -> ::Integer\nend\n"

  def models(default, edges)
    [{ owner: "Parcel", default_scoped: default, associations: [] }, { owner: "Box", associations: edges }]
  end

  def test_a_shared_reader_requires_every_scope_to_be_clear
    Hegel.test(test_cases: 60, seed: 18) do |tc|
      default = tc.draw(sampled_from([false, true, nil]))
      scopes = Array.new(tc.draw(integers(min_value: 0, max_value: 4))) { tc.draw(sampled_from([false, true])) }
      edges = scopes.map { |scope| EDGE.merge(scoped: scope) }
      assert_equal default == false && !scopes.empty? && scopes.none?, Count.targets(models(default, edges)).any?
    end
  end

  def test_a_lambda_is_recorded_on_a_collection
    source = "class Box < ApplicationRecord\n  has_many :parcels, -> { group(:stamp) }\nend"
    call = PortableSchema.parse(source).first.body.body.first
    row = { stem: "box", blocked: [], table: "boxes" }
    edge = PortableSchema.edge(row, call, [{ owner: "Parcel", table: "parcels" }],
      { "boxes" => { "id" => true }, "parcels" => { "box_id" => true } })
    assert edge.fetch(:scoped)
    assert_empty Count.targets(models(false, [edge, EDGE]))
  end

  def test_the_certificate_keeps_the_block_free_count_and_checks_its_result
    text, report = written("collection_counts", text: BEFORE, report: { models: models(false, [EDGE]) },
      sources: {}, seen: Count::SEEN)
    assert_equal 1, Count.probe(text, report)
    assert_certificate(
      "no column" => [Count::EXPRESSION, ""],
      "a block with the column" => ["(::String) ->", "(::String) { () -> bool } ->"],
      "an unknown result" => ["(::String) -> ::Integer", "(::String) -> untyped"]
    ) { |*change| certified("collection_counts", report:, signatures: change.empty? ? text : text.sub(*change)) }
    report[:rows].first[:scopes] = [false, true]
    refute certified("collection_counts", report:, signatures: text).first
  end
end
