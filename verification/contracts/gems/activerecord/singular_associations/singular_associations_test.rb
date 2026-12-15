# frozen_string_literal: true

# What the contract says of the readers of a made-up scan: a plain has_one
# and one ordered by a column read the target or nil, while a has_one
# with another option, an order by an unknown column, or a target the
# owner names another way stays as the scan left it.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "../../../../models/portable_scanned_model"
require_relative "singular_associations"

class SingularAssociationsTest < Minitest::Test
  include Contracts::ContractCase

  SEEN = Contracts::SingularAssociations::SEEN.transform_keys(&:to_s)
  SCHEMA = <<~RUBY
    ActiveRecord::Schema.define do
      create_table "buyers" do |t|
        t.string "name"
      end
      create_table "orders" do |t|
        t.integer "buyer_id"
        t.datetime "placed_at"
      end
    end
  RUBY

  def scan(body, seen: SEEN, order: "")
    files = { "app/models/application_record.rb" => "class ApplicationRecord < ActiveRecord::Base; end",
      "app/models/buyer.rb" => "class Buyer < ApplicationRecord\n  #{body}\nend",
      "app/models/order.rb" => "class Order < ApplicationRecord\n  belongs_to :buyer\n#{order}end" }
    report = PortableSchema.scan(files, SCHEMA)
    models = PortableScannedModel.all(report.fetch(:models), files, SCHEMA)
    text, noted = written("singular_associations", files:, models:, sources: {}, seen:)
    [text, noted, models.to_h { [_1.name, _1] }]
  end

  def test_a_plain_and_an_ordered_has_one_read_the_target_or_nil
    ["has_one :order", 'has_one :latest, -> { order(placed_at: :desc, id: :asc) }, class_name: "Order"'].each do |body|
      text, report, models = scan(body)
      reader = models.fetch("Buyer").associations.find { _1.kind == :has_one }
      assert_equal ["::Order?", "Order", "buyer_id"], [reader.type, reader[:target], reader[:foreign_key]]
      assert_equal "", text
      assert_equal [reader.name], report.fetch(:rows).map { _1.fetch(:name) }
    end
  end

  def test_other_has_ones_stay_as_the_scan_left_them
    ["has_one :latest, -> { order(placed_at: direction) }, class_name: \"Order\"",
      "has_one :latest, -> { order(missing: :desc) }, class_name: \"Order\"",
      'has_one :latest, class_name: "Order", foreign_key: :buyer_id',
      "has_one :order\n  class Order; end"].each do |body|
      _, report, models = scan(body)
      reader = models.fetch("Buyer").associations.find { _1.kind == :has_one }
      assert_nil reader.type, body
      assert_equal [], report.fetch(:rows)
    end
  end

  def test_the_options_of_a_has_one
    contract = ->(source) { Contracts::SingularAssociations.contract(PortableSchema.parse(source).first) }
    assert_equal({ class_name: "Order", order: { "placed_at" => "desc", "id" => "asc" } },
      contract.('has_one :latest, -> { order(placed_at: :desc, id: :asc) }, class_name: "Order"'))
    assert_equal({ class_name: nil, order: nil }, contract.("has_one :order"))
    assert_nil contract.("has_one :latest, -> { order(sql) }")
    assert_nil contract.("has_one :latest, class_name: klass")
  end

  def test_nothing_is_said_without_the_conformance
    assert_raises(RuntimeError) { scan("has_one :order", seen: SEEN.merge("selected" => false)) }
  end
end
