# frozen_string_literal: true

# Check schema and model migrations against a real in-memory SQLite database
# in Active Record, observing the runtime behavior of the same caller reads and
# writes before and after each migration.
require "active_record"
require "json"

module MigrationConformance
  def self.observe
    result = yield
    { status: "ok", class: result.class.name }
  rescue StandardError => e
    { status: "raised", error: e.class.name, message: e.message.lines.first.to_s.strip }
  end

  def self.build_database
    ActiveRecord::Base.establish_connection(adapter: "sqlite3", database: ":memory:")
    ActiveRecord::Migration.verbose = false
    ActiveRecord::Schema.define do
      create_table :customers, force: true do |t|
        t.string :name, null: false
      end
      create_table :coupons, force: true do |t|
        t.string :code, null: false
      end
      create_table :orders, force: true do |t|
        t.integer :customer_id, null: false
        t.integer :coupon_id
        t.string :status, null: false, default: "pending"
        t.text :note
      end
      create_table :line_items, force: true do |t|
        t.integer :order_id, null: false
        t.string :sku, null: false
      end
    end
  end

  def self.fresh_models(order_assoc: :default)
    @seq = (@seq || 0) + 1
    mod = const_set(:"Run#{@seq}", Module.new)
    customer = mod.const_set(:Customer, Class.new(ActiveRecord::Base) { self.table_name = "customers" })
    coupon = mod.const_set(:Coupon, Class.new(ActiveRecord::Base) { self.table_name = "coupons" })
    line_item = mod.const_set(:LineItem, Class.new(ActiveRecord::Base) { self.table_name = "line_items" })
    order = mod.const_set(:Order, Class.new(ActiveRecord::Base) do
      self.table_name = "orders"
      belongs_to :customer, class_name: customer.name
      case order_assoc
      when :default
        belongs_to :coupon, optional: true, class_name: coupon.name
        has_many :line_items, class_name: line_item.name, foreign_key: :order_id
      when :without_coupon
        has_many :line_items, class_name: line_item.name, foreign_key: :order_id
      when :has_one_line_items
        belongs_to :coupon, optional: true, class_name: coupon.name
        has_one :line_items, class_name: line_item.name, foreign_key: :order_id
      when :coupon_as_customer
        belongs_to :coupon, optional: true, class_name: customer.name, foreign_key: :coupon_id
        has_many :line_items, class_name: line_item.name, foreign_key: :order_id
      end
    end)
    [customer, coupon, order, line_item]
  end

  def self.seed(customer_class, coupon_class, order_class, line_item_class)
    c = customer_class.create!(name: "Ada")
    cp = coupon_class.create!(code: "SAVE10")
    o = order_class.create!(customer: c, coupon: cp, status: "paid", note: "rush")
    line_item_class.create!(order_id: o.id, sku: "BOOK-1")
    [c, cp, o]
  end

  def self.run_scenario(name, order_assoc: :default)
    build_database
    customer_class, coupon_class, order_class, line_item_class = fresh_models(order_assoc: :default)
    _, _, order = seed(customer_class, coupon_class, order_class, line_item_class)
    yield(order) if block_given?
    if order_assoc != :default
      _, _, order_class, = fresh_models(order_assoc:)
    else
      order_class.reset_column_information
    end
    reloaded = order_class.find(order.id)
    {
      scenario: name,
      read_note: observe { reloaded.note },
      read_note_upcase: observe { reloaded.note&.upcase },
      read_status_upcase: observe { reloaded.status.upcase },
      write_note_string: observe { reloaded.update!(note: "gift") },
      write_note_nil: observe { reloaded.update!(note: nil) },
      write_status_nil: observe { reloaded.update!(status: nil) },
      read_coupon_code: observe { reloaded.coupon&.code },
      read_coupon_id: observe { reloaded.coupon_id },
      read_line_items_count: observe { reloaded.line_items.count }
    }
  end

  def self.run_all
    {
      activerecord: ActiveRecord.version.to_s,
      scenarios: [
        run_scenario("baseline"),
        run_scenario("add_column") do
          ActiveRecord::Schema.define { add_column :orders, :reference, :string }
        end,
        run_scenario("remove_column") do
          ActiveRecord::Schema.define { remove_column :orders, :note }
        end,
        run_scenario("tighten_null") do
          ActiveRecord::Schema.define { change_column_null :orders, :note, false }
        end,
        run_scenario("relax_null") do |order|
          ActiveRecord::Schema.define { change_column_null :orders, :status, true }
          order.class.reset_column_information
          order.reload.update!(status: nil)
        end,
        run_scenario("change_column_type") do |order|
          ActiveRecord::Schema.define { change_column :orders, :note, :integer }
          order.class.reset_column_information
          order.reload.update!(note: 42)
        end,
        run_scenario("remove_foreign_key") do
          ActiveRecord::Schema.define { remove_column :orders, :coupon_id }
        end,
        run_scenario("remove_association", order_assoc: :without_coupon),
        run_scenario("change_association_kind", order_assoc: :has_one_line_items),
        run_scenario("change_association_target", order_assoc: :coupon_as_customer)
      ]
    }
  end
end

puts JSON.pretty_generate(MigrationConformance.run_all) if $PROGRAM_NAME == __FILE__
