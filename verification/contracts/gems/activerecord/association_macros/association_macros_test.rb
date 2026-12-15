# frozen_string_literal: true

# What the contract puts on the sheets of made-up models: a typed
# overload for each declaration the association contract typed, the
# library's untyped call for each other declaration of the same kind, and
# a scope lambda that reads the target's query where the call names its
# target plainly. And which model a scope lambda runs on.

require "minitest/autorun"
require "prism"
require_relative "../../../contract_case"
require_relative "../../../../models/portable_schema"
require_relative "../../../../queries/portable_model_sheet"
require_relative "association_macros"

class AssociationMacrosTest < Minitest::Test
  include Contracts::ContractCase

  MODELS = [{ owner: "Shelf", table: "shelves", stem: "shelf" }, { owner: "Parcel", table: "parcels", stem: "parcel" },
    { owner: "Stamp", table: "stamps", stem: "stamp" }].freeze

  def sheet(body, contracts, name: "Shelf")
    klass = PortableSchema.parse("class #{name} < ApplicationRecord\n#{body}\nend").first
    PortableModelSheet.new(name, { columns: [], blocked: [], associations: [] }, klass).tap do |sheet|
      sheet.found(association_contracts: contracts)
    end
  end

  def test_typed_declarations_and_the_untyped_calls_beside_them
    shelf = sheet(<<~RUBY, [{ kind: :has_many, name: "parcels", target: "Parcel", line: 2, order: ["label"], options: "dependent: :destroy" }])
      has_many :parcels, -> { order(:label) }, dependent: :destroy
      has_many :stamps, -> { where(code: "x") }
      has_many :notes
    RUBY
    _, report = written("association_macros", models: [shelf, sheet("", [], name: "Stamp")], report: { models: MODELS })
    assert_equal "  def self.has_many: (:parcels, ^() [self: ::Parcel::_Query] -> ::Parcel::_Query, dependent: :destroy) -> void\n" \
      "    | (:stamps, ^() [self: ::Stamp::_Query] -> untyped, **untyped) ?{ (*untyped) -> untyped } -> void\n" \
      "    | (:stamps, *untyped, **untyped) ?{ (*untyped) -> untyped } -> void\n" \
      "    | (:notes, *untyped, **untyped) ?{ (*untyped) -> untyped } -> void\n", shelf.members(:model)
    assert_equal [{ name: "Shelf", kinds: [{ kind: :has_many, declared: [{ name: "parcels", target: "Parcel", options: "dependent: :destroy", scoped: true }] }] }],
      report.fetch(:models)
  end

  # A kind with no typed declaration is written only where a scope lambda
  # reads a model that has a query interface.
  def test_an_untyped_kind_is_written_for_its_scope_lambdas_alone
    plain = sheet("belongs_to :shelf", [], name: "Parcel")
    scoped = sheet("has_one :stamp, -> { order(:code) }", [], name: "Parcel")
    written("association_macros", models: [plain, sheet("", [], name: "Stamp")], report: { models: MODELS })
    assert_equal "", plain.members(:model)
    written("association_macros", models: [scoped, sheet("", [], name: "Stamp")], report: { models: MODELS })
    assert_equal "  def self.has_one: (:stamp, ^() [self: ::Stamp::_Query] -> untyped, **untyped) ?{ (*untyped) -> untyped } -> void\n" \
      "    | (:stamp, *untyped, **untyped) ?{ (*untyped) -> untyped } -> void\n", scoped.members(:model)
  end

  def test_a_scope_lambda_runs_on_the_model_the_declaration_names
    models = { "Stamp" => { table: "stamps", stem: "stamp" }, "Parcel" => { table: "parcels", stem: "parcel" },
               "Label" => { table: "labels", stem: "label" } }
    target = lambda do |line|
      call = Prism.parse(line).value.statements.body.first
      Contracts::AssociationMacros.scope_target(call, models)
    end
    assert_equal "Stamp", target.('has_many :stamps, -> { where(note: nil) }, dependent: :destroy')
    assert_equal "Parcel", target.('has_many :sent_parcels, -> { where(x: 1) }, through: :stamps, source: :parcel')
    assert_equal "Label", target.('has_many :printed_labels, -> { where(void_at: nil) }, class_name: "Label"')
    assert_nil target.('has_many :stamps, ->(user) { where(user:) }')
    assert_nil target.('has_many :stamps')
    assert_nil target.('has_many :boxes, -> { where(x: 1) }')
    assert_nil target.('belongs_to :item, -> { where(x: 1) }, polymorphic: true')
  end
end
