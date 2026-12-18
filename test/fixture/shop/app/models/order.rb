# frozen_string_literal: true

class Order < ApplicationRecord
  Id = Class.new(TypedId)
  attribute :id, Id.type
  attribute :customer_id, Customer::Id.type
  attribute :total, Money::Type.new

  attribute :gift_wrap, :boolean
  alias_attribute :remark, :note

  belongs_to :customer
  belongs_to :coupon, optional: true
  has_many :line_items, dependent: :destroy, inverse_of: :order
  accepts_nested_attributes_for :line_items

  enum :status, { pending: "pending", paid: "paid", shipped: "shipped" }, default: "pending"

  # The block extends the relation the scope returns.
  scope :placed, -> { where.not(placed_at: nil) } do
    def newest_first = order(placed_at: :desc)
  end

  def summary = "#{status}: #{total.cents}"

  def annotate(text, author = nil, pinned: false)
    update!(note: [author, text].compact.join(": "))
    pinned
  end

  include Printable
end
