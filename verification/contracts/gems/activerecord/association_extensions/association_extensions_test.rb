# frozen_string_literal: true

# What the contract writes for made-up models: a has_many that a module
# of the application extends, and a has_many whose block sums a money
# column over one value of an enum. Each reader gives the collection with
# the module, and the module declares its methods. Without a conformance
# it says nothing of a model. The certificate holds the written reader
# and the module's methods to the rows.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "association_extensions"
require_relative "../../../../models/portable_scanned_model"
require_relative "../../../../application/portable_models"

class AssociationExtensionsTest < Minitest::Test
  include Contracts::ContractCase

  Extensions = Contracts::AssociationExtensions
  SEEN = { extension: Extensions::EXTENSION, block_extension: Extensions::BLOCK, reserved_relation_methods: %w[where sum] }.freeze

  SCHEMA = <<~RUBY
    ActiveRecord::Schema[8.0].define(version: 1) do
      create_table "crates", force: :cascade do |t|
        t.string "label", null: false
      end
      create_table "racks", force: :cascade do |t|
        t.string "label", null: false
      end
      create_table "parcels", force: :cascade do |t|
        t.integer "crate_id", null: false
        t.integer "rack_id", null: false
        t.string "status", null: false
        t.integer "total"
      end
    end
  RUBY

  FILES = {
    "app/models/application_record.rb" => "class ApplicationRecord < ActiveRecord::Base\nend\n",
    "app/models/parcel_listing.rb" => "module ParcelListing\n  def heading = \"Parcel list\"\nend\n",
    "app/models/crate.rb" => "class Crate < ApplicationRecord\n  has_many :parcels, extend: ParcelListing\nend\n",
    "app/models/rack.rb" => "class Rack < ApplicationRecord\n  has_many :parcels do\n    def paid_total = where(status: \"paid\").sum(:total)\n  end\nend\n",
    "app/models/parcel.rb" => "class Parcel < ApplicationRecord\n  belongs_to :crate\n  belongs_to :rack\n  " \
      "enum :status, { paid: \"paid\", open: \"open\" }\n  attribute :total, Money::Type.new\nend\n"
  }.freeze

  def scan(files = FILES)
    report = Schema.scan(files, SCHEMA)
    # The money stage says which columns hold money; here the test does.
    report.fetch(:models).find { _1[:owner] == "Parcel" }.fetch(:columns).find { _1[:name] == "total" }[:codec] = :money
    [report, PortableScannedModel.all(report.fetch(:models), files, SCHEMA)]
  end

  def test_a_module_and_a_block_extend_their_collections
    report, models = scan
    text, written = written("association_extensions", files: FILES, models:, sources: {}, seen: SEEN)
    assert_equal <<~RBS, text
      module ::ParcelListing
        def heading: () -> ::String
      end
      module ::Rack::ParcelsAssociationExtension : ::Rack::_Parcels
        def paid_total: () -> (::Money | 0)
      end
      interface ::Crate::_Parcels
        include ::Parcel::_Rows
      end
      interface ::Rack::_Parcels
        include ::Parcel::_Rows
      end
    RBS
    assert_equal [%w[Crate parcels ParcelListing]], written.fetch(:named).map { _1.values_at(:owner, :association, :module) }
    assert_equal [%w[Rack parcels Rack::ParcelsAssociationExtension]], written.fetch(:blocks).map { _1.values_at(:owner, :association, :module) }
    rendered = PortableModels.render(report)
    assert_includes rendered, "  def parcels: () -> (::Crate::_Parcels & ::ParcelListing)\n"
    assert_includes rendered, "  def parcels: () -> (::Rack::_Parcels & ::Rack::ParcelsAssociationExtension)\n"
    rack = models.find { _1.name == "Rack" }.association("parcels")
    assert_equal "Rack::ParcelsAssociationExtension", rack[:block_extension]
  end

  def test_only_pure_additions_are_read_from_a_module
    modules = ->(body, reserved = []) { Extensions.modules({ "app/models/parcel_listing.rb" => "module ParcelListing\n#{body}\nend" }, reserved) }
    assert_equal [{ name: "heading", type: "::String", line: 2 }], modules.('def heading = "Parcel list"').fetch("ParcelListing").fetch(:methods)
    assert_empty modules.("def where = 1", ["where"])
    assert_empty modules.("def heading = lookup")
    assert_empty modules.("def heading = 1\ndef heading = 2")
  end

  def test_a_block_sums_one_money_column_over_one_value_of_an_enum
    contract = lambda do |method, reserved = []|
      Extensions.method_contract(Schema.parse("has_many :orders do\n#{method}\nend").first.block, reserved)
    end
    assert_equal({ column: "total", field: "status", value: "paid", name: "paid_total", type: "(::Money | 0)", line: 2 },
      contract.('def paid_total = where(status: "paid").sum(:total)'))
    assert_nil contract.("def paid_total(status) = where(status: status).sum(:total)")
    assert_nil contract.('def paid_total = where(status: "paid").sum(column)')
    assert_nil contract.('def paid_total = where(status: "paid", id: 1).sum(:total)')
    assert_nil contract.('def where = where(status: "paid").sum(:total)', ["where"])
  end

  def test_nothing_is_said_of_a_model_when_no_conformance_ran
    report, models = scan
    _, written = written("association_extensions", files: FILES, models:, sources: {})
    assert_equal "no conformance ran", written.fetch(:unresolved)
    refute_includes PortableModels.render(report), "def parcels"
  end

  def test_no_extended_collection_needs_no_conformance
    files = FILES.merge("app/models/crate.rb" => "class Crate < ApplicationRecord\n  has_many :parcels\nend\n",
      "app/models/rack.rb" => "class Rack < ApplicationRecord\n  has_many :parcels\nend\n")
    _, models = scan(files)
    text, written = written("association_extensions", files:, models:, sources: {})
    assert_equal ["", [], []], [text, written.fetch(:named), written.fetch(:blocks)]
  end

  def row(owner, mod, methods)
    { owner:, association: "parcels", module: mod, interface: "::#{owner}::_Parcels", target: "Parcel",
      methods: methods.map { |name, type| { name:, type: } } }
  end

  def signatures(owner, mod, declared, reader: "(::#{owner}::_Parcels & ::#{mod})")
    "class ::#{owner}\n  def parcels: () -> #{reader}\nend\nmodule ::#{mod}\n" +
      declared.map { |name, type| "  def #{name}: () -> #{type}\n" }.join + "end\n"
  end

  def certify(rows, text)
    certified("association_extensions", report: { observations: SEEN, named: rows, blocks: [] }, signatures: text)
  end

  def test_the_certificate_holds_the_reader_and_the_methods
    many = (1..MANY).map { ["heading_#{_1}", LONG_TYPE] }
    ok, printed = certify([row("Crate", "ParcelListing", many)], signatures("Crate", "ParcelListing", many))
    assert ok, printed
    ok, = certify([row("Crate", "ParcelListing", [%w[heading ::String]])], signatures("Crate", "ParcelListing", [%w[heading ::Integer]]))
    refute ok
    ok, = certify([row("Crate", "ParcelListing", [%w[heading ::String]])],
      signatures("Crate", "ParcelListing", [%w[heading ::String]], reader: "::Crate::_Parcels"))
    refute ok
  end
end
