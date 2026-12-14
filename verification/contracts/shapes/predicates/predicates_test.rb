# frozen_string_literal: true

# What the contract reads as a predicate, and the bytes it writes on a
# made-up model pair: a shelf whose parcels each name the stamp that
# franked them.

require "minitest/autorun"
require_relative "../../contract_case"
require_relative "predicates"
# The probe measures the uses with the checker of the pipeline.
require_relative "../../../application/portable"

class PredicatesTest < Minitest::Test
  include Contracts::ContractCase

  def infer(expr)
    node = PortableSchema.parse("def lookup(person) = #{expr}").first
    model = { owner: "Book", associations: [{ name: "notes", kind: :has_many, type: "Rows", target: "Note" }] }
    models = {
      "Note" => { owner: "Note", columns: [{ name: "text", type: "::String?" }, { name: "author_id", type: "::Integer?" }],
                  associations: [{ name: "author", kind: :belongs_to, type: "::Author?", target: "Author", foreign_key: "author_id" }] },
      "Author" => { owner: "Author", columns: [{ name: "id", type: "::Integer?" }] }
    }
    Contracts::Predicates.infer(node, model, models)
  end

  def test_evidence_precedes_naming
    query = "notes.find { |n| n.author_id == person.id }&.text"
    row = infer(query)
    assert_equal "Author", row[:parameter]
    assert_equal "::String?", row[:result]
    assert_equal "bool", infer("notes.any? { |n| n.author_id == person.id }")[:result]
    assert_nil infer(query.sub("author_id", "book_id"))
    assert_nil infer(query.sub("person.id", "n.id"))
    assert_nil infer(query.sub("person.id", "person.code"))
    assert_nil infer(query.sub("&.", "."))
    assert_nil infer(query.sub("|n| n", "_1"))
  end

  SHELF = <<~RUBY
    class Shelf < ApplicationRecord
      has_many :parcels
      def franked_by?(stamp) = parcels.any? { |parcel| parcel.stamp_id == stamp.id }
      def label_for(stamp) = parcels.find { |parcel| parcel.stamp_id == stamp.id }&.label
      def twice(stamp) = parcels.any? { |parcel| parcel.stamp_id == stamp.id }
      def twice(stamp) = false
      private
      def hidden?(stamp) = parcels.any? { |parcel| parcel.stamp_id == stamp.id }
    end
  RUBY

  MODELS = [
    { owner: "Shelf", path: "app/models/shelf.rb", columns: [{ name: "id", type: "::Integer?" }],
      associations: [{ name: "parcels", kind: :has_many, type: "Rows", target: "Parcel" }] },
    { owner: "Parcel", path: "app/models/parcel.rb",
      columns: [{ name: "id", type: "::Integer?" }, { name: "stamp_id", type: "::Integer?" }, { name: "label", type: "::String?" }],
      associations: [{ name: "stamp", kind: :belongs_to, type: "::Stamp?", target: "Stamp", foreign_key: "stamp_id" }] },
    { owner: "Stamp", path: "app/models/stamp.rb", columns: [{ name: "id", type: "::Integer?" }], associations: [] }
  ].freeze

  FILES = {
    "app/models/shelf.rb" => SHELF,
    "app/models/parcel.rb" => "class Parcel < ApplicationRecord\n  belongs_to :stamp\nend\n",
    "app/models/stamp.rb" => "class Stamp < ApplicationRecord\nend\n"
  }.freeze

  def test_one_block_for_the_model_with_predicates
    text, report = written("predicates", text: "class ::Shelf\nend\n", files: FILES, report: { models: MODELS })
    assert_equal <<~RBS, text
      class ::Shelf
      end
      class ::Shelf
        def franked_by?: (::Stamp) -> bool
        def label_for: (::Stamp) -> ::String?
      end
    RBS
    assert_equal [%w[franked_by? any? bool], ["label_for", "find", "::String?"]],
      report.fetch(:rows).map { _1.values_at(:name, :operation, :result) }
    assert report[:written]
  end

  def test_the_checker_takes_the_record_of_the_key_and_refuses_nil
    text, report = written("predicates", text: "class ::Shelf\nend\nclass ::Stamp\nend\n", files: FILES, report: { models: MODELS })
    assert_equal 2, Contracts::Predicates.probe(text, report)
  end

  def test_no_predicate_writes_nothing_and_notes_an_empty_list
    files = FILES.merge("app/models/shelf.rb" => "class Shelf < ApplicationRecord\n  has_many :parcels\nend\n")
    text, report = written("predicates", text: "class ::Shelf\nend\n", files:, report: { models: MODELS })
    assert_equal "class ::Shelf\nend\n", text
    assert_equal [], report.fetch(:rows)
  end
end
