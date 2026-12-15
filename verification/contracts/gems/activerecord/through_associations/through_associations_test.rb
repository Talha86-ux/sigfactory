# frozen_string_literal: true

# What the contract says of the readers of a made-up scan: a has_many
# through two direct collections reads the target's rows through an
# interface of its own, a source that the bridge could also name stays
# left, and the certificate holds the reader to that interface, also for
# many owners with long names.

require "minitest/autorun"
require "json"
require_relative "../../../contract_case"
require_relative "../../../../models/portable_scanned_model"
require_relative "through_associations"
require_relative "../../../../application/portable_models"

class ThroughAssociationsTest < Minitest::Test
  include Contracts::ContractCase

  SEEN = Contracts::ThroughAssociations::SEEN.transform_keys(&:to_s)

  def schema(owners)
    keys = owners.map { "    t.integer \"#{table(_1).delete_suffix('s')}_id\"\n" }.join
    tables = owners.map { "  create_table \"#{table(_1)}\" do |t|\n    t.string \"name\"\n  end\n" }.join
    "ActiveRecord::Schema.define do\n#{tables}  create_table \"orders\" do |t|\n#{keys}  end\n" \
      "  create_table \"items\" do |t|\n    t.integer \"order_id\"\n  end\nend\n"
  end

  def table(owner) = "#{owner.gsub(/([a-z])([A-Z])/, '\1_\2').downcase}s"

  def files(owners, bridge)
    owners.to_h do |owner|
      ["app/models/#{table(owner).delete_suffix('s')}.rb",
        "class #{owner} < ApplicationRecord\n  has_many :orders\n  has_many :items, through: :orders\nend"]
    end.merge("app/models/application_record.rb" => "class ApplicationRecord < ActiveRecord::Base; end",
      "app/models/order.rb" => bridge, "app/models/item.rb" => "class Item < ApplicationRecord; end")
  end

  BRIDGE = "class Order < ApplicationRecord\n  has_many :items\nend"

  # The signatures the render writes after the contract, its report, and
  # the models.
  def scan(owners = ["Account"], bridge = BRIDGE, seen: SEEN)
    files, schema = files(owners, bridge), schema(owners)
    report = Schema.scan(files, schema)
    models = PortableScannedModel.all(report.fetch(:models), files, schema)
    text, noted = written("through_associations", files:, models:, sources: {}, seen:)
    [PortableModels.render(report) + text, noted, models.to_h { [_1.name, _1] }]
  end

  def test_composes_two_direct_collection_links
    text, noted, models = scan
    items = models.fetch("Account").association("items")
    assert_equal ["::Account::_ItemsThrough", "Item", "orders"], [items.type, items[:target], items[:through]]
    row = noted.fetch(:rows).first
    assert_equal %w[Account Order Item account_id order_id],
      row.values_at(:owner, :bridge, :target, :bridge_foreign_key, :source_foreign_key)
    assert_includes text, "interface ::Account::_ItemsThrough\n  def find: () { (::Item) -> boolish } -> ::Item?\n"
    assert_includes text, "def items: () -> ::Account::_ItemsThrough"
  end

  def test_rejects_an_ambiguous_source
    _, noted, models = scan(["Account"], "class Order < ApplicationRecord\n  has_many :items\n  has_one :item\nend")
    assert_empty noted.fetch(:rows)
    assert_nil models.fetch("Account").association("items").type
  end

  def certify(text, noted)
    certified("through_associations", report: { rows: JSON.parse(JSON.generate(noted.fetch(:rows))) }, signatures: text)
  end

  def test_the_certificate_holds_the_reader_to_its_interface
    text, noted = scan
    assert_equal [true, ""], certify(text, noted)
    assert_raises(RuntimeError) { certify(text.sub("def items: () -> ::Account::_ItemsThrough", "def items: () -> untyped"), noted) }
    assert_raises(RuntimeError) { certify(text.sub("_ItemsThrough\n  def find: () { (::Item) -> boolish } -> ::Item?", "_ItemsThrough\n  def find: () { (::Order) -> boolish } -> ::Order?"), noted) }
  end

  def test_the_certificate_takes_many_owners_with_long_names
    owners = (1..MANY).map { "Archived#{'Parcel' * 16}Owner#{_1}" }
    text, noted = scan(owners)
    assert_equal owners.size, noted.fetch(:rows).size
    assert_equal [true, ""], certify(text, noted)
  end
end
