# frozen_string_literal: true

# What the contract says of made-up models: an own id and a foreign key
# read with an identifier class are that identifier, a has_many of a model
# with a typed id gets its id reader, a column read twice or a key the
# class body names otherwise is left as the scan read it, and nothing is
# said without the application's codec or its conformance.

require "minitest/autorun"
require "tmpdir"
require_relative "../../../contract_case"
require_relative "typed_ids"
require_relative "../../../../models/portable_scanned_model"

class TypedIdsTest < Minitest::Test
  include Contracts::ContractCase

  CODEC = "class TypedId\nend\n"
  SCHEMA = <<~RUBY
    ActiveRecord::Schema[8.0].define(version: 1) do
      create_table "bins", force: :cascade do |t|
      end
      create_table "parcels", force: :cascade do |t|
        t.integer "bin_id"
      end
    end
  RUBY

  def files(bin_id: "attribute :bin_id, Bin::Id.type")
    {
      "app/models/application_record.rb" => "class ApplicationRecord < ActiveRecord::Base\nend\n",
      "app/models/typed_id.rb" => CODEC,
      "app/models/bin.rb" => "class Bin < ApplicationRecord\n  Id = Class.new(TypedId)\n  attribute :id, Id.type\n  has_many :parcels, dependent: :destroy\nend\n",
      "app/models/parcel.rb" => "class Parcel < ApplicationRecord\n  Id = Class.new(TypedId)\n  attribute :id, Id.type\n  #{bin_id}\nend\n"
    }
  end

  def run_on(files, codec: CODEC, seen: true)
    models = PortableScannedModel.all(PortableSchema.scan(files.select { |path, _| path.start_with?("app/") }, SCHEMA).fetch(:models), files, SCHEMA)
    Dir.mktmpdir do |root|
      FileUtils.mkdir_p(File.join(root, "app/models"))
      File.write(File.join(root, "app/models/typed_id.rb"), codec) if codec
      observed = { codec: Digest::SHA256.hexdigest(CODEC) } if seen
      text, report = written("typed_ids", files:, root:, models:, sources: {}, seen: observed)
      [text, report, models]
    end
  end

  def test_an_identifier_column_is_its_identifier_and_a_collection_reads_a_list
    text, report, models = run_on(files)
    bin, parcel = %w[Bin Parcel].map { |name| models.find { _1.name == name } }
    assert_equal [["Bin", "id", "Bin::Id"], ["Parcel", "id", "Parcel::Id"], ["Parcel", "bin_id", "Bin::Id"]],
      report.fetch(:fields).map { _1.values_at(:owner, :field, :nominal) }
    assert_equal ["::Bin::Id?", "(::Bin::Id | ::Integer | ::String)?"], parcel.column("bin_id").then { [_1.type, _1[:input_type]] }
    assert_equal "::Bin::Id?", bin.column("id").type
    assert_equal [["parcel_ids", "::Array[::Parcel::Id?]"]], report.fetch(:readers).map { _1.values_at(:method, :type) }
    assert_includes text, "class ::Bin::Id < ::TypedId[::Integer]\n"
    assert_includes text, "class ::Bin\n  def parcel_ids: () -> ::Array[::Parcel::Id?]\nend\n"
    assert text.start_with?(PortableCustomAttributes.signatures)
  end

  def test_a_column_the_class_body_names_again_is_left_as_the_scan_read_it
    _, report, models = run_on(files(bin_id: "attribute :bin_id, Bin::Id.type\n  attribute :bin_id, :integer"))
    assert_equal %w[id id], report.fetch(:fields).map { _1.fetch(:field) }
    assert_equal [nil, "explicit model definition"], models.find { _1.name == "Parcel" }.column("bin_id").then { [_1.type, _1.left] }
  end

  def test_nothing_is_said_without_the_codec_or_its_conformance
    [run_on(files, codec: nil), run_on(files, seen: false), run_on(files, codec: "class TypedId\n  # another\nend\n")].each do |text, report, models|
      assert_equal "", text
      assert report.key?(:unresolved)
      assert(models.all? { _1.entries.zero? })
    end
  end
end
