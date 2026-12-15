# frozen_string_literal: true

require "minitest/autorun"
require_relative "portable_scanned_model"
require_relative "../application/portable_models"

class PortableScannedModelTest < Minitest::Test
  SCHEMA = <<~RUBY
    ActiveRecord::Schema[8.0].define(version: 1) do
      create_table "crates", force: :cascade do |t|
        t.string "label", null: false
        t.json "layout"
      end
      create_table "parcels", force: :cascade do |t|
        t.integer "crate_id", null: false
        t.integer "weight"
      end
    end
  RUBY

  FILES = {
    "app/models/application_record.rb" => "class ApplicationRecord < ActiveRecord::Base\nend\n",
    "app/models/crate.rb" => "class Crate < ApplicationRecord\n  has_many :parcels, extend: ParcelListing\nend\n",
    "app/models/parcel.rb" => "class Parcel < ApplicationRecord\n  belongs_to :crate\nend\n"
  }.freeze

  def scan
    report = Schema.scan(FILES, SCHEMA)
    [report, PortableScannedModel.all(report.fetch(:models), FILES, SCHEMA).to_h { [_1.name, _1] }]
  end

  def test_a_model_is_the_scan_of_its_class_and_its_readers
    _, models = scan
    crate = models.fetch("Crate")
    assert_equal ["app/models/crate.rb", 1, "crates"], [crate.path, crate.line, crate.table]
    assert_equal [:has_many], crate.calls.map(&:name)
    assert_equal [%w[id label layout], %w[parcels]], [crate.columns.map(&:name), crate.associations.map(&:name)]
    assert_equal ["::String?", nil], [crate.column("label").type, crate.column("label").left]
    assert_equal [nil, "unsupported storage"], [crate.column("layout").type, crate.column("layout").left]
    parcels = crate.association("parcels")
    assert_equal [:has_many, nil, "unsupported options", "Crate#parcels"], [parcels.kind, parcels.type, parcels.left, parcels.to_s]
    assert_equal "has_many :parcels, extend: ParcelListing", parcels.call.slice
    assert_equal "Crate", models.fetch("Parcel").association("crate")[:target]
  end

  # The scan refuses an option it does not know. A stage that holds the
  # option's meaning asks what the scan reads with the option allowed.
  def test_a_stage_types_a_reader_that_the_scan_left
    report, models = scan
    crate = models.fetch("Crate")
    parcels = crate.association("parcels")
    found = parcels.allowing(extension: "ParcelListing")
    assert_equal({ target: "Parcel", foreign_key: "crate_id", key_table: "parcels", type: "::Parcel::_Rows" }, found)
    assert_equal({ reason: "unsupported options" }, parcels.allowing(extension: "Other"))
    assert_equal 0, crate.entries
    parcels.gives("(::Crate::_Parcels & ::ParcelListing)", **found.except(:type), extension: "ParcelListing")
    assert_equal [1, nil, "ParcelListing", "Parcel"], [crate.entries, parcels.left, parcels[:extension], parcels[:target]]
    # The row of the scan is the one record: the render reads what was said.
    assert_includes PortableModels.render(report), "class ::Crate < ::ApplicationRecord\n  def id: () -> ::Integer?\n  def label: () -> ::String?\n  def parcels: () -> (::Crate::_Parcels & ::ParcelListing)\nend\n"
  end

  def test_a_reader_is_typed_once_unless_the_stage_names_the_type_it_replaces
    _, models = scan
    id = models.fetch("Crate").column("id")
    assert_match(/Crate#id has the type ::Integer\?, not none/, assert_raises(ArgumentError) { id.gives("::CrateId?") }.message)
    assert_match(/Crate#id has the type ::Integer\?, not ::String\?/, assert_raises(ArgumentError) { id.gives("::CrateId?", in_place_of: "::String?") }.message)
    id.gives("::CrateId?", in_place_of: "::Integer?", input_type: "::CrateId | ::Integer")
    assert_equal ["::CrateId?", "::CrateId | ::Integer"], [id.type, id[:input_type]]
    layout = models.fetch("Crate").column("layout")
    assert_match(/Crate#layout: reason is the scan's to say/, assert_raises(ArgumentError) { layout.gives("::String?", reason: "none") }.message)
    assert_raises(RBS::ParsingError) { layout.gives("::String |") }
    assert_equal [nil, "unsupported storage", 1], [layout.type, layout.left, models.fetch("Crate").entries]
  end

  def test_a_stage_gives_its_own_reason_for_a_reader_it_cannot_type
    _, models = scan
    crate = models.fetch("Crate")
    crate.association("parcels").stays_left("module with arguments")
    assert_equal [nil, "module with arguments", 1], [crate.association("parcels").type, crate.association("parcels").left, crate.entries]
    assert_match(/Crate#label has the type/, assert_raises(ArgumentError) { crate.column("label").stays_left("no reason") }.message)
  end
end
