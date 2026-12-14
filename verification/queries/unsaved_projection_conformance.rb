# frozen_string_literal: true

ENV["DATABASE_URL"] = "sqlite3::memory:"
require_relative "../../test/fixture/shop/config/environment"
raise unless ActiveRecord::Base.connection_db_config.database == ":memory:"
ActiveRecord::Schema.verbose = false
load Rails.root.join("db/schema.rb")

raise if LineItem.columns_hash.fetch("sku").null
order = Order.new
raise unless order.line_items.map(&:sku) == []
line = order.line_items.build
raise unless line.new_record? && order.line_items.map(&:sku) == [nil]
line.sku = "example"
raise unless order.line_items.map(&:sku) == ["example"]
puts "Rails association projection can include nil for an unsaved NOT NULL attribute"
