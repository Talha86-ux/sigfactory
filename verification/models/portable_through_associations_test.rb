# frozen_string_literal: true

require "minitest/autorun"
require_relative "portable_through_associations"

class PortableThroughAssociationsTest < Minitest::Test
  SCHEMA = <<~RUBY
    ActiveRecord::Schema.define do
      create_table "accounts" do |t|
        t.string "name"
      end
      create_table "orders" do |t|
        t.integer "account_id"
      end
      create_table "items" do |t|
        t.integer "order_id"
      end
    end
  RUBY

  # What the conformance writes once it saw a through association hold on
  # the application's gems: one answer per behavior it tried.
  OBSERVED = %w[empty direct filtered owner_filter write_blocked deleted].to_h { [_1, true] }

  def scan(bridge)
    files = {
      "app/models/application_record.rb" => "class ApplicationRecord < ActiveRecord::Base; end",
      "app/models/account.rb" => "class Account < ApplicationRecord\n  has_many :orders\n  has_many :items, through: :orders\nend",
      "app/models/order.rb" => bridge,
      "app/models/item.rb" => "class Item < ApplicationRecord; end"
    }
    models = PortableSchema.scan(files, SCHEMA).fetch(:models)
    PortableThroughAssociations.enrich(files, models, { "through" => OBSERVED })
  end

  def test_composes_two_direct_collection_links
    rows = scan("class Order < ApplicationRecord\n  has_many :items\nend")
    assert_equal 1, rows.size
    assert_equal %w[Account Order Item account_id order_id],
      rows.first.values_at(:owner, :bridge, :target, :bridge_foreign_key, :source_foreign_key)
    assert rows.first.fetch(:delete_all)
  end

  def test_rejects_an_ambiguous_source
    rows = scan("class Order < ApplicationRecord\n  has_many :items\n  has_one :item\nend")
    assert_empty rows
  end
end
