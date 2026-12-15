# frozen_string_literal: true

ActiveRecord::Schema[8.1].define(version: 1) do
  create_table "customers", force: :cascade do |t|
    t.string "name", null: false
    t.string "email"
    t.json "preferences"
    t.text "settings"
    t.string "invite_token"
    t.timestamps
  end

  create_table "coupons", force: :cascade do |t|
    t.string "code", null: false
    t.integer "percent", null: false
    t.date "expires_on"
    t.string "type"
  end

  create_table "orders", force: :cascade do |t|
    t.integer "customer_id", null: false
    t.integer "coupon_id"
    t.string "status", null: false, default: "pending"
    t.integer "total", null: false, default: 0
    t.datetime "placed_at"
    t.text "note"
    t.timestamps
  end

  create_table "line_items", force: :cascade do |t|
    t.integer "order_id", null: false
    t.string "sku", null: false
    t.integer "quantity", null: false, default: 1
    t.integer "unit_price", null: false
    t.timestamps
  end

  create_table "comments", force: :cascade do |t|
    t.string "commentable_type", null: false
    t.integer "commentable_id", null: false
    t.text "body", null: false
    t.datetime "created_at", null: false
  end

  create_table "tracking_shipments", force: :cascade do |t|
    t.string "number", null: false
    t.string "carrier"
  end

  create_table "tracking_scans", force: :cascade do |t|
    t.integer "shipment_id", null: false
    t.string "place", null: false
    t.datetime "scanned_at"
  end

  add_foreign_key "line_items", "orders"
end
